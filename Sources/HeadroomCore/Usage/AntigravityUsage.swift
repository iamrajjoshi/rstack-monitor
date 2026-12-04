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
        fetchedAt: Date = Date(),
        calendar: Calendar = .current
    ) -> AccountUsage {
        let nextMidnight = calendar.nextDate(
            after: fetchedAt,
            matching: DateComponents(hour: 0, minute: 0, second: 0),
            matchingPolicy: .nextTime
        )

        let dailyPct = min(100, (Double(counts.totalDaily) / totalDailyLimit) * 100)
        let weeklyPct = min(100, (Double(counts.totalWeekly) / totalWeeklyLimit) * 100)

        let session = LimitWindow(percent: dailyPct, resetsAt: nextMidnight, label: "Today")
        let weekly = LimitWindow(percent: weeklyPct, resetsAt: nil, label: "Week")

        let scoped: [LimitWindow] = Tier.allCases.compactMap { tier in
            let wCount = counts.tierWeekly[tier] ?? 0
            let dCount = counts.tierDaily[tier] ?? 0
            guard wCount > 0 || dCount > 0 else { return nil }
            let dPct = (Double(dCount) / tier.dailyLimit) * 100
            let wPct = (Double(wCount) / tier.weeklyLimit) * 100
            let pct = min(100, max(dPct, wPct))
            return LimitWindow(percent: pct, resetsAt: nil, label: tier.label)
        }

        return AccountUsage(
            session: session,
            weekly: weekly,
            scoped: scoped,
            fetchedAt: fetchedAt,
            staleness: .fresh
        )
    }
}

public struct AntigravityUsageClient: UsageProvider {
    private let brainRootsProvider: @Sendable () -> [URL]

    public init(brainRootsProvider: @escaping @Sendable () -> [URL] = { AntigravityUsage.defaultBrainRoots() }) {
        self.brainRootsProvider = brainRootsProvider
    }

    public func fetch(account: Account) async throws -> AccountUsage {
        let now = Date()
        let counts = AntigravityUsage.scan(brainRoots: brainRootsProvider(), now: now)
        return AntigravityUsage.usage(from: counts, fetchedAt: now)
    }
}
