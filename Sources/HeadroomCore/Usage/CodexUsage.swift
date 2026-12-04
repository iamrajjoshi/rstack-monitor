import Foundation

public enum CodexUsage {
    private struct Response: Decodable {
        struct RateLimit: Decodable {
            struct Window: Decodable {
                let usedPercent: Double?
                let resetAt: Double?
                let limitWindowSeconds: Double?
            }
            let primaryWindow: Window?
            let secondaryWindow: Window?
        }
        struct ResetSummary: Decodable {
            let availableCount: Int?
        }
        struct Credits: Decodable {
            let hasCredits: Bool?
            let unlimited: Bool?
            let overageLimitReached: Bool?
            let balance: String?
        }
        struct SpendControl: Decodable {
            struct IndividualLimit: Decodable {
                let used: Double?
                let limit: Double?
                let resetAt: Double?
            }
            let reached: Bool?
            let individualLimit: IndividualLimit?
        }
        let email: String?
        let planType: String?
        let rateLimit: RateLimit?
        let credits: Lenient<Credits>?
        let spendControl: Lenient<SpendControl>?
        // `Lenient`, not a bare `ResetSummary?` — a malformed reset block must
        // not throw and take the rate-limit windows down with it; see
        // `Lenient`.
        let rateLimitResetCredits: Lenient<ResetSummary>?
    }

    private static func window(_ window: Response.RateLimit.Window?, defaultLabel: String) -> LimitWindow? {
        guard let used = window?.usedPercent else { return nil }
        let label: String
        if let secs = window?.limitWindowSeconds, secs >= 5 * 86_400 {
            label = "Week"
        } else {
            label = defaultLabel
        }
        return LimitWindow(
            percent: used,
            resetsAt: window?.resetAt.map { Date(timeIntervalSince1970: $0) },
            label: label
        )
    }

    /// Every Codex credit is a "Full reset (Weekly + 5 hr)".
    private static let clearedWindows = ["5 hours", "Week"]

    private static func resets(from summary: Response.ResetSummary?) -> ResetCredits? {
        guard let count = summary?.availableCount, count > 0 else { return nil }
        // Usable whenever one is held. `applicable_available_count` is not a
        // gate: it sat at 0 beside a held credit (2026-09-24), and the Codex
        // CLI offers "Redeem reset" on `available_count` alone without ever
        // reading it. When there is nothing to reset, the server says so
        // (`nothing_to_reset`) and the credit stays banked.
        return ResetCredits(
            available: count,
            expiresAt: nil,
            clears: clearedWindows,
            usableNow: true,
            blockedReason: nil,
            claimID: ""
        )
    }

    private struct CreditList: Decodable {
        struct Credit: Decodable {
            let id: String
            let status: String?
            let expiresAt: String?
        }
        let credits: [Credit]
    }

    /// The credit to spend next: the available one that expires first, so a
    /// reset is never lost to its date while a later one is used. One still
    /// marked available after its expiry at `now` is skipped — neither
    /// spendable nor a date to warn by, and as the earliest it would withdraw
    /// every good credit (see `ResetCredits.current(now:)`).
    public static func parseCreditDetails(_ data: Data, now: Date) throws -> (expiresAt: Date?, claimID: String)? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let list = try decoder.decode(CreditList.self, from: data)
        let next = list.credits
            .filter { $0.status == "available" }
            .map { (credit: $0, expiresAt: AnthropicUsage.date($0.expiresAt)) }
            .filter { $0.expiresAt.map { $0 > now } ?? true }
            .min { ($0.expiresAt ?? .distantFuture) < ($1.expiresAt ?? .distantFuture) }
        guard let next else { return nil }
        return (next.expiresAt, next.credit.id)
    }

    public static func parse(
        _ data: Data,
        fetchedAt: Date
    ) throws -> (usage: AccountUsage, email: String?, plan: String?) {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let response = try decoder.decode(Response.self, from: data)

        var session = window(response.rateLimit?.primaryWindow, defaultLabel: "5 hours")
        let weekly = window(response.rateLimit?.secondaryWindow, defaultLabel: "Week")
        var statusNote: String?

        if let rawBal = response.credits?.value?.balance, let bal = Double(rawBal), bal > 0 {
            statusNote = "\(LocalTokenStats.formatCompact(Int(bal.rounded()))) credits available"
        }

        // Usage-based Business plans (e.g. `self_serve_business_usage_based`)
        // have no fixed 5-hour/weekly rate-limit windows; they report credits
        // and spend_control instead.
        if session == nil && weekly == nil {
            let isUsageBased = response.planType?.contains("usage_based") == true
                || response.credits?.value?.hasCredits == true
                || response.credits?.value?.unlimited == true
            if isUsageBased {
                if let ind = response.spendControl?.value?.individualLimit,
                   let used = ind.used, let limit = ind.limit, limit > 0 {
                    session = LimitWindow(
                        percent: min(max((used / limit) * 100, 0), 100),
                        resetsAt: ind.resetAt.map { Date(timeIntervalSince1970: $0) },
                        label: "Spend cap"
                    )
                } else if response.credits?.value?.overageLimitReached == true
                            || response.spendControl?.value?.reached == true {
                    session = LimitWindow(percent: 100, resetsAt: nil, label: "Spend cap")
                } else {
                    statusNote = "Usage-based plan — no fixed rate limits."
                }
            }
        }

        let usage = AccountUsage(
            session: session,
            weekly: weekly,
            scoped: [],
            fetchedAt: fetchedAt,
            staleness: .fresh,
            resets: resets(from: response.rateLimitResetCredits?.value),
            statusNote: statusNote
        )
        return (usage, response.email, response.planType)
    }
}

public struct CodexUsageClient: UsageProvider {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetch(account: Account) async throws -> AccountUsage {
        let (data, response) = try await session.data(for: request(HeadroomConstants.codexUsageURL, account: account))
        try checkStatus(response)
        let usage = try CodexUsage.parse(data, fetchedAt: Date()).usage
        guard let resets = usage.resets else { return usage }
        return usage.replacingResets(await detailed(resets, account: account, now: usage.fetchedAt))
    }

    /// The expiry and the credit id come from a second endpoint. Its failure
    /// costs only the date: the count is already known, and the reading itself
    /// must not fail over a detail.
    private func detailed(_ resets: ResetCredits, account: Account, now: Date) async -> ResetCredits {
        guard let (data, response) = try? await session.data(for: request(HeadroomConstants.codexResetCreditsURL, account: account)),
              (try? checkStatus(response)) != nil,
              let details = try? CodexUsage.parseCreditDetails(data, now: now)
        else { return resets }
        return ResetCredits(
            available: resets.available,
            expiresAt: details.expiresAt,
            clears: resets.clears,
            usableNow: resets.usableNow,
            blockedReason: resets.blockedReason,
            claimID: details.claimID
        )
    }

    private func request(_ url: URL, account: Account) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("Bearer \(account.accessToken)", forHTTPHeaderField: "Authorization")
        if let id = account.accountId {
            request.setValue(id, forHTTPHeaderField: "ChatGPT-Account-Id")
        }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }
}
