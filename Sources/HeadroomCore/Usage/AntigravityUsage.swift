import Foundation

/// Reads Antigravity and Gemini usage directly from local session transcripts.
///
/// Adapted from the tracking logic in muradjabir/gemini_usage_menubar: scans
/// `transcript.jsonl` files modified in the last 7 days using memory-mapped
/// `memmem` scanning, counting `USER_INPUT` prompts per model tier and mapping
/// them against daily and weekly plan baselines.
public enum AntigravityUsage {
    public enum Tier: String, CaseIterable, Sendable {
        case neon
        case hydrogen
        case carbon
        case argon
        case claude
        case flash

        public var label: String {
            switch self {
            case .neon: "Neon"
            case .hydrogen: "Hydrogen"
            case .carbon: "Carbon"
            case .argon: "Argon"
            case .claude: "Claude"
            case .flash: "Flash"
            }
        }

        public var dailyLimit: Double {
            switch self {
            case .neon, .hydrogen: 25
            case .carbon, .argon, .claude: 20
            case .flash: 100
            }
        }

        public var weeklyLimit: Double {
            switch self {
            case .neon, .hydrogen: 30
            case .carbon, .argon, .claude: 25
            case .flash: 500
            }
        }
    }

    public static let totalDailyLimit: Double = 100
    public static let totalWeeklyLimit: Double = 500

    public struct Counts: Equatable, Sendable {
        public var totalDaily: Int = 0
        public var totalWeekly: Int = 0
        public var tierDaily: [Tier: Int] = [:]
        public var tierWeekly: [Tier: Int] = [:]

        public init(
            totalDaily: Int = 0,
            totalWeekly: Int = 0,
            tierDaily: [Tier: Int] = [:],
            tierWeekly: [Tier: Int] = [:]
        ) {
            self.totalDaily = totalDaily
            self.totalWeekly = totalWeekly
            self.tierDaily = tierDaily
            self.tierWeekly = tierWeekly
        }
    }

    /// Default brain directories containing `<convId>/.system_generated/logs/transcript.jsonl`:
    /// - `~/.gemini/<app>/brain` (Antigravity CLI / desktop)
    /// - `~/.rstack/userdata/providers/antigravity/<hash>/<app>/brain` (rstack code ACP)
    public static func defaultBrainRoots(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        fileManager: FileManager = .default
    ) -> [URL] {
        var roots: [URL] = []

        let geminiDir = home.appendingPathComponent(".gemini")
        if let subdirs = try? fileManager.contentsOfDirectory(at: geminiDir, includingPropertiesForKeys: nil) {
            for appDir in subdirs {
                let brainDir = appDir.appendingPathComponent("brain")
                if fileManager.fileExists(atPath: brainDir.path) {
                    roots.append(brainDir)
                }
            }
        }

        let rstackAgyDir = home
            .appendingPathComponent(".rstack")
            .appendingPathComponent("userdata")
            .appendingPathComponent("providers")
            .appendingPathComponent("antigravity")
        if let hashDirs = try? fileManager.contentsOfDirectory(at: rstackAgyDir, includingPropertiesForKeys: nil) {
            for hashDir in hashDirs {
                if let appDirs = try? fileManager.contentsOfDirectory(at: hashDir, includingPropertiesForKeys: nil) {
                    for appDir in appDirs {
                        let brainDir = appDir.appendingPathComponent("brain")
                        if fileManager.fileExists(atPath: brainDir.path) {
                            roots.append(brainDir)
                        }
                    }
                }
            }
        }

        return roots
    }

    /// Classifies a model string or settings-change line into an Antigravity tier.
    public static func classifyTier(from lowercasedLine: String) -> Tier? {
        if lowercasedLine.contains("neon") { return .neon }
        if lowercasedLine.contains("hydrogen") { return .hydrogen }
        if lowercasedLine.contains("carbon") { return .carbon }
        if lowercasedLine.contains("argon") { return .argon }
        if lowercasedLine.contains("claude") { return .claude }
        if lowercasedLine.contains("flash") { return .flash }
        if lowercasedLine.contains("pro") { return .argon }
        return nil
    }

    public static func scan(
        brainRoots: [URL],
        now: Date = Date(),
        calendar: Calendar = .current,
        fileManager: FileManager = .default
    ) -> Counts {
        let todayStart = calendar.startOfDay(for: now)
        let sevenDaysAgo = now.addingTimeInterval(-7 * 86_400)

        let isoWithFraction = ISO8601DateFormatter()
        isoWithFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]

        let userInputNeedle = [UInt8]("\"type\":\"USER_INPUT\"".utf8)
        let plannerNeedle = [UInt8]("\"type\":\"PLANNER_RESPONSE\"".utf8)
        let modelFieldNeedle = [UInt8]("\"model\":\"".utf8)
        let settingsNeedle = [UInt8]("USER_SETTINGS_CHANGE".utf8)
        let modelSelectionNeedle = [UInt8]("Model Selection".utf8)
        let createdAtNeedle = [UInt8]("\"created_at\":\"".utf8)

        let resourceKeys: Set<URLResourceKey> = [.contentModificationDateKey]
        var counts = Counts()

        for brainDir in brainRoots {
            guard let convDirs = try? fileManager.contentsOfDirectory(at: brainDir, includingPropertiesForKeys: nil) else {
                continue
            }

            for convDir in convDirs {
                let transcriptPath = convDir
                    .appendingPathComponent(".system_generated")
                    .appendingPathComponent("logs")
                    .appendingPathComponent("transcript.jsonl")

                guard let values = try? transcriptPath.resourceValues(forKeys: resourceKeys),
                      let modDate = values.contentModificationDate,
                      modDate >= sevenDaysAgo
                else {
                    continue
                }

                guard let data = try? Data(contentsOf: transcriptPath, options: .alwaysMapped) else {
                    continue
                }

                // Track each prompt's date and tier so a PLANNER_RESPONSE immediately
                // following USER_INPUT can refine the tier if no settings change preceded it.
                var currentTier: Tier = .flash
                var pendingPromptIndex: Int?
                var prompts: [(date: Date, tier: Tier)] = []

                data.withUnsafeBytes { rawBuffer in
                    guard let ptr = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                    let totalBytes = rawBuffer.count
                    var lineStart = 0

                    while lineStart < totalBytes {
                        var lineEnd = lineStart
                        while lineEnd < totalBytes && ptr[lineEnd] != 10 {
                            lineEnd += 1
                        }

                        let lineLen = lineEnd - lineStart
                        if lineLen > 0 {
                            let linePtr = ptr + lineStart

                            if memmem(linePtr, lineLen, settingsNeedle, settingsNeedle.count) != nil ||
                               memmem(linePtr, lineLen, modelSelectionNeedle, modelSelectionNeedle.count) != nil {
                                let lineStr = String(
                                    decoding: UnsafeBufferPointer(start: linePtr, count: lineLen),
                                    as: UTF8.self
                                ).lowercased()
                                if let detected = classifyTier(from: lineStr) {
                                    currentTier = detected
                                    if let idx = pendingPromptIndex {
                                        prompts[idx].tier = detected
                                    }
                                }
                            }

                            if memmem(linePtr, lineLen, plannerNeedle, plannerNeedle.count) != nil,
                               let modelRaw = memmem(linePtr, lineLen, modelFieldNeedle, modelFieldNeedle.count) {
                                let modelMatch = UnsafeRawPointer(modelRaw).assumingMemoryBound(to: UInt8.self)
                                let start = modelMatch.advanced(by: modelFieldNeedle.count)
                                let remaining = lineLen - (start - linePtr)
                                var len = 0
                                while len < remaining && start[len] != 34 {
                                    len += 1
                                }
                                if len > 0 {
                                    let modelStr = String(
                                        decoding: UnsafeBufferPointer(start: start, count: len),
                                        as: UTF8.self
                                    ).lowercased()
                                    if let detected = classifyTier(from: modelStr) {
                                        currentTier = detected
                                        if let idx = pendingPromptIndex {
                                            prompts[idx].tier = detected
                                            pendingPromptIndex = nil
                                        }
                                    }
                                }
                            }

                            if memmem(linePtr, lineLen, userInputNeedle, userInputNeedle.count) != nil,
                               let matchRaw = memmem(linePtr, lineLen, createdAtNeedle, createdAtNeedle.count) {
                                let createdMatch = UnsafeRawPointer(matchRaw).assumingMemoryBound(to: UInt8.self)
                                let startOfTime = createdMatch.advanced(by: createdAtNeedle.count)
                                let remaining = lineLen - (startOfTime - linePtr)
                                var timeLen = 0
                                while timeLen < remaining && startOfTime[timeLen] != 34 {
                                    timeLen += 1
                                }
                                if timeLen > 0 {
                                    let dateStr = String(
                                        decoding: UnsafeBufferPointer(start: startOfTime, count: timeLen),
                                        as: UTF8.self
                                    )
                                    if let date = isoWithFraction.date(from: dateStr) ?? isoPlain.date(from: dateStr) {
                                        prompts.append((date: date, tier: currentTier))
                                        pendingPromptIndex = prompts.count - 1
                                    }
                                }
                            }
                        }

                        lineStart = lineEnd + 1
                    }
                }

                for entry in prompts {
                    if entry.date >= sevenDaysAgo {
                        counts.totalWeekly += 1
                        counts.tierWeekly[entry.tier, default: 0] += 1
                    }
                    if entry.date >= todayStart {
                        counts.totalDaily += 1
                        counts.tierDaily[entry.tier, default: 0] += 1
                    }
                }
            }
        }

        return counts
    }

    public static func usage(
        from counts: Counts,
        dailyBudget: Int = 0,
        fetchedAt: Date = Date(),
        calendar: Calendar = .current
    ) -> AccountUsage {
        let nextMidnight = calendar.nextDate(
            after: fetchedAt,
            matching: DateComponents(hour: 0, minute: 0, second: 0),
            matchingPolicy: .nextTime
        )

        let tierBreakdown = Tier.allCases.compactMap { tier -> String? in
            let d = counts.tierDaily[tier] ?? 0
            return d > 0 ? "\(tier.label) \(d)" : nil
        }
        let breakdownText = tierBreakdown.isEmpty ? "" : " (\(tierBreakdown.joined(separator: ", ")))"
        let summaryNote = counts.totalWeekly == 0
            ? "Enterprise · No recent local prompts."
            : "Enterprise · \(counts.totalDaily) today\(breakdownText) · \(counts.totalWeekly) this week"

        if dailyBudget > 0 {
            let dailyPct = min(100, ((Double(counts.totalDaily) / Double(dailyBudget)) * 1000.0).rounded() / 10.0)
            let weeklyBudget = Double(dailyBudget * 7)
            let weeklyPct = min(100, ((Double(counts.totalWeekly) / weeklyBudget) * 1000.0).rounded() / 10.0)
            return AccountUsage(
                session: LimitWindow(percent: dailyPct, resetsAt: nextMidnight, label: "Today"),
                weekly: LimitWindow(percent: weeklyPct, resetsAt: nil, label: "Week"),
                scoped: [],
                fetchedAt: fetchedAt,
                staleness: .fresh,
                statusNote: summaryNote
            )
        }

        return AccountUsage(
            session: nil,
            weekly: nil,
            scoped: [],
            fetchedAt: fetchedAt,
            staleness: .fresh,
            statusNote: summaryNote
        )
    }

    // MARK: - Live Connect-RPC Quota Parsing

    private struct QuotaSummaryEnvelope: Decodable {
        struct ResponseBody: Decodable {
            struct Group: Decodable {
                struct Bucket: Decodable {
                    let bucketId: String?
                    let displayName: String?
                    let remainingFraction: Double?
                    let resetTime: String?
                }
                let displayName: String?
                let buckets: [Bucket]?
            }
            let groups: [Group]?
        }
        let response: ResponseBody?
    }

    /// Parses `RetrieveUserQuotaSummary` JSON from the local Antigravity
    /// Connect-RPC server into real per-pool `AccountUsage` windows.
    public static func parseQuotaSummary(_ data: Data, fetchedAt: Date = Date()) -> AccountUsage? {
        guard let envelope = try? JSONDecoder().decode(QuotaSummaryEnvelope.self, from: data),
              let groups = envelope.response?.groups,
              !groups.isEmpty
        else { return nil }

        let allBuckets = groups.flatMap { $0.buckets ?? [] }
        guard !allBuckets.isEmpty else { return nil }

        func pool(for bucket: QuotaSummaryEnvelope.ResponseBody.Group.Bucket) -> String {
            let key = "\(bucket.bucketId ?? "") \(bucket.displayName ?? "")".lowercased()
            if key.contains("argon") { return "Argon" }
            if key.contains("carbon") { return "Carbon" }
            if key.contains("flash") { return "Flash" }
            if key.contains("claude") || key.contains("gpt") || key.contains("opus") || key.contains("sonnet") {
                return "Claude / GPT"
            }
            return "Gemini"
        }

        let isoWithFrac = ISO8601DateFormatter()
        isoWithFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]

        // Track the tightest (lowest remainingFraction) bucket in each pool.
        var tightest: [String: (remaining: Double, resetsAt: Date?)] = [:]
        for bucket in allBuckets {
            guard let remaining = bucket.remainingFraction else { continue }
            let clamped = min(max(remaining, 0), 1)
            let name = pool(for: bucket)
            let resetDate = bucket.resetTime.flatMap { isoWithFrac.date(from: $0) ?? isoPlain.date(from: $0) }
            if let existing = tightest[name] {
                if clamped < existing.remaining {
                    tightest[name] = (clamped, resetDate ?? existing.resetsAt)
                } else if existing.resetsAt == nil, let resetDate {
                    tightest[name] = (existing.remaining, resetDate)
                }
            } else {
                tightest[name] = (clamped, resetDate)
            }
        }

        // GCP-managed Enterprise tiers (e.g. `gcp-ge-plus-tier`) return a placeholder
        // summary where every bucket reports `remainingFraction == 1.0` with no `resetTime`.
        // Reject that placeholder so the client falls back to local transcript tracking.
        let hasRealSignal = tightest.values.contains { $0.remaining < 1.0 || $0.resetsAt != nil }
        guard hasRealSignal else { return nil }

        let orderedNames = ["Gemini", "Argon", "Carbon", "Flash", "Claude / GPT"]
        let windows: [LimitWindow] = orderedNames.compactMap { name in
            guard let entry = tightest[name] else { return nil }
            let rawPercent = ((1.0 - entry.remaining) * 1000.0).rounded() / 10.0
            let usedPercent = min(max(rawPercent, 0), 100)
            return LimitWindow(percent: usedPercent, resetsAt: entry.resetsAt, label: name)
        }

        guard !windows.isEmpty else { return nil }
        return AccountUsage(
            session: windows.first,
            weekly: windows.count > 1 ? windows[1] : nil,
            scoped: Array(windows.dropFirst(2)),
            fetchedAt: fetchedAt,
            staleness: .fresh
        )
    }
}

/// Accepts self-signed TLS certificates on loopback (`127.0.0.1`) only.
private final class LoopbackTLSDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           challenge.protectionSpace.host == "127.0.0.1",
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}

public struct AntigravityUsageClient: UsageProvider {
    private let brainRootsProvider: @Sendable () -> [URL]
    private let dailyBudgetProvider: @Sendable () -> Int
    private let preferLiveRPC: Bool

    public init(
        brainRootsProvider: @escaping @Sendable () -> [URL] = { AntigravityUsage.defaultBrainRoots() },
        dailyBudgetProvider: @escaping @Sendable () -> Int = { Preferences().antigravityDailyBudget },
        preferLiveRPC: Bool = true
    ) {
        self.brainRootsProvider = brainRootsProvider
        self.dailyBudgetProvider = dailyBudgetProvider
        self.preferLiveRPC = preferLiveRPC
    }

    public func fetch(account: Account) async throws -> AccountUsage {
        let now = Date()
        if preferLiveRPC, let live = await fetchLiveQuotaSummary(fetchedAt: now) {
            return live
        }
        let counts = AntigravityUsage.scan(brainRoots: brainRootsProvider(), now: now)
        return AntigravityUsage.usage(from: counts, dailyBudget: dailyBudgetProvider(), fetchedAt: now)
    }

    private func fetchLiveQuotaSummary(fetchedAt: Date) async -> AccountUsage? {
        let ports = discoverListeningPorts()
        guard !ports.isEmpty else { return nil }

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2.0
        config.timeoutIntervalForResource = 3.0
        let delegate = LoopbackTLSDelegate()
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        for port in ports {
            guard let url = URL(string: "https://127.0.0.1:\(port)/exa.language_server_pb.LanguageServerService/RetrieveUserQuotaSummary") else {
                continue
            }
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.httpBody = Data("{}".utf8)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")

            guard let (data, response) = try? await session.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let parsed = AntigravityUsage.parseQuotaSummary(data, fetchedAt: fetchedAt)
            else { continue }
            return parsed
        }
        return nil
    }

    /// Finds loopback TCP ports currently bound by local `antigravity` processes.
    private func discoverListeningPorts() -> [Int] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        proc.arguments = ["-nP", "-iTCP", "-sTCP:LISTEN", "-a", "-c", "antigravi"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return []
        }
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        var ports: [Int] = []
        for line in output.split(separator: "\n") {
            guard let range = line.range(of: "127.0.0.1:") else { continue }
            let after = line[range.upperBound...]
            let digits = after.prefix(while: { $0.isNumber })
            if let port = Int(digits), !ports.contains(port) {
                ports.append(port)
            }
        }
        return ports
    }
}
