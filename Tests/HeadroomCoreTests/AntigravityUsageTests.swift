import Testing
import Foundation
@testable import HeadroomCore

@Suite("AntigravityUsage")
struct AntigravityUsageTests {
    private func makeTempBrainDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("headroom-agy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func writeTranscript(in brainDir: URL, convID: String, lines: [String]) throws {
        let logsDir = brainDir
            .appendingPathComponent(convID)
            .appendingPathComponent(".system_generated")
            .appendingPathComponent("logs")
        try FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)
        let content = lines.joined(separator: "\n") + "\n"
        try content.write(to: logsDir.appendingPathComponent("transcript.jsonl"), atomically: true, encoding: .utf8)
    }

    @Test func scansModelSettingsAndPlannerResponsesAcrossWindows() throws {
        let brainDir = try makeTempBrainDir()
        defer { try? FileManager.default.removeItem(at: brainDir) }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        let now = Date()
        let todayStr = iso.string(from: now.addingTimeInterval(-60))
        let threeDaysAgoStr = iso.string(from: now.addingTimeInterval(-3 * 86_400))
        let tenDaysAgoStr = iso.string(from: now.addingTimeInterval(-10 * 86_400))

        try writeTranscript(in: brainDir, convID: "conv-1", lines: [
            #"{"type":"USER_INPUT","created_at":""# + todayStr + #"","content":"hi"}"#,
            #"{"type":"PLANNER_RESPONSE","created_at":""# + todayStr + #"","model":"gemini-4-neon-medium"}"#,
            #"{"type":"USER_INPUT","created_at":""# + threeDaysAgoStr + #"","content":"older"}"#,
            #"{"type":"PLANNER_RESPONSE","created_at":""# + threeDaysAgoStr + #"","model":"gemini-4-carbon-medium"}"#,
            #"{"type":"USER_INPUT","created_at":""# + tenDaysAgoStr + #"","content":"expired"}"#,
        ])

        try writeTranscript(in: brainDir, convID: "conv-2", lines: [
            #"{"type":"USER_SETTINGS_CHANGE","content":"Model Selection changed to Hydrogen"}"#,
            #"{"type":"USER_INPUT","created_at":""# + todayStr + #"","content":"using hydrogen"}"#,
        ])

        let counts = AntigravityUsage.scan(brainRoots: [brainDir], now: now)
        #expect(counts.totalDaily == 2)
        #expect(counts.totalWeekly == 3)
        #expect(counts.tierDaily[.neon] == 1)
        #expect(counts.tierWeekly[.neon] == 1)
        #expect(counts.tierWeekly[.carbon] == 1)
        #expect(counts.tierDaily[.hydrogen] == 1)
        #expect(counts.tierWeekly[.hydrogen] == 1)
    }

    @Test func mapsCountsToHeadroomAccountUsage() {
        let counts = AntigravityUsage.Counts(
            totalDaily: 25,
            totalWeekly: 100,
            tierDaily: [.neon: 5, .flash: 20],
            tierWeekly: [.neon: 15, .flash: 85]
        )
        // Counts-only mode (default dailyBudget == 0): no artificial percentage cap
        let countsOnly = AntigravityUsage.usage(from: counts, dailyBudget: 0, fetchedAt: Date())
        #expect(countsOnly.windows.isEmpty)
        #expect(countsOnly.statusNote == "Enterprise · 25 today (Neon 5, Flash 20) · 100 this week")

        // Custom daily budget mode (e.g. 100/day -> 25% today, 100/700 = 14.3% week)
        let budgeted = AntigravityUsage.usage(from: counts, dailyBudget: 100, fetchedAt: Date())
        #expect(budgeted.session?.label == "Today")
        #expect(budgeted.session?.percent == 25)
        #expect(budgeted.weekly?.label == "Week")
        #expect(budgeted.weekly?.percent == 14.3)
    }

    @Test func discoversBothGeminiAndRstackBrainRoots() throws {
        let fakeHome = try makeTempBrainDir()
        defer { try? FileManager.default.removeItem(at: fakeHome) }

        let geminiBrain = fakeHome.appendingPathComponent(".gemini/antigravity-cli/brain")
        let rstackBrain = fakeHome.appendingPathComponent(".rstack/userdata/providers/antigravity/abc123/antigravity-acp/brain")
        try FileManager.default.createDirectory(at: geminiBrain, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: rstackBrain, withIntermediateDirectories: true)

        let roots = Set(AntigravityUsage.defaultBrainRoots(home: fakeHome).map(\.standardizedFileURL))
        #expect(roots.contains(geminiBrain.standardizedFileURL))
        #expect(roots.contains(rstackBrain.standardizedFileURL))
    }

    @Test func localAntigravityLoginCreatesAccountWithoutBrowser() async throws {
        let store = AccountStore(secrets: InMemorySecretStore())
        var openedBrowser = false
        let flow = LoginFlow(store: store) { _ in openedBrowser = true }
        let account = try await flow.logIn(provider: .antigravity)
        #expect(!openedBrowser)
        #expect(account.provider == .antigravity)
        #expect(account.email == "Local")
        #expect(try store.load() == [account])
    }

    @Test func pollerRefreshesLocalProviderWithoutMinimumIntervalFloor() async throws {
        let store = AccountStore(secrets: InMemorySecretStore())
        let account = Account(provider: .antigravity, email: "Local", expiresAt: .distantFuture)
        try store.upsert(account)

        let client = AntigravityUsageClient(brainRootsProvider: { [] }, preferLiveRPC: false)
        let poller = Poller(store: store, providers: [.antigravity: client])

        let first = await poller.refreshOne(account: account)
        let second = await poller.refreshOne(account: account)
        #expect(first.staleness == .fresh)
        #expect(second.staleness == .fresh)
    }

    @Test func parsesLiveConnectRPCQuotaSummaryPools() throws {
        let json = """
        {
          "response": {
            "groups": [
              {
                "displayName": "All Models",
                "buckets": [
                  {"bucketId": "gemini-4-neon-medium", "displayName": "Gemini 4 Neon (Medium)", "remainingFraction": 0.75, "resetTime": "2026-12-04T06:00:00Z"},
                  {"bucketId": "gemini-4-carbon-medium", "displayName": "Gemini 4 Carbon (Medium)", "remainingFraction": 0.9},
                  {"bucketId": "gemini-3.8-flash-medium", "displayName": "Gemini 3.8 Flash (Medium)", "remainingFraction": 1.0},
                  {"bucketId": "claude-opus", "displayName": "Claude Opus", "remainingFraction": 0.4, "resetTime": "2026-12-04T08:00:00Z"}
                ]
              }
            ]
          }
        }
        """
        let usage = try #require(AntigravityUsage.parseQuotaSummary(Data(json.utf8)))
        #expect(usage.windows.map(\.label) == ["Gemini", "Carbon", "Flash", "Claude / GPT"])
        #expect(usage.windows[0].percent == 25)
        #expect(usage.windows[1].percent == 10)
        #expect(usage.windows[2].percent == 0)
        #expect(usage.windows[3].percent == 60)
    }

    @Test func computesWindowPaceAndRunoutWhenBurningFast() throws {
        let now = Date()
        // 5-hour window, 4 hours remaining -> 20% elapsed, 60% used -> burning fast!
        let window = LimitWindow(percent: 60, resetsAt: now.addingTimeInterval(4 * 3600), label: "5 hours")
        let pace = try #require(WindowPace.compute(for: window, now: now))
        #expect(abs(pace.elapsedFraction - 0.20) < 0.01)
        #expect(pace.isAheadOfPace)
        #expect(pace.estimatedRunout != nil)
    }

    @Test func computesOnPaceWhenUsageTracksBehindElapsedTime() throws {
        let now = Date()
        // 7-day window, 1 day remaining -> ~86% elapsed, 60% used -> on pace!
        let window = LimitWindow(percent: 60, resetsAt: now.addingTimeInterval(86_400), label: "Week")
        let pace = try #require(WindowPace.compute(for: window, now: now))
        #expect(!pace.isAheadOfPace)
        #expect(pace.estimatedRunout == nil)
    }

    @Test func formatsCompactLocalTokenSummaryWithCacheHitRate() {
        let stats = LocalTokenStats(inputTokens: 400_000, cacheReadTokens: 1_600_000, outputTokens: 50_000)
        #expect(stats.cacheHitPercent == 80)
        #expect(stats.formattedSummary == "Today · 450.0K tok · 80% cache")
    }
}
