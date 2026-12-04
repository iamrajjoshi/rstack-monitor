import Foundation

/// Lightweight scanner for today's local token volume and cache hit rate across
/// Antigravity transcripts (no external dependencies).
public struct LocalTokenStats: Equatable, Sendable {
    public let inputTokens: Int
    public let cacheReadTokens: Int
    public let outputTokens: Int

    public init(inputTokens: Int = 0, cacheReadTokens: Int = 0, outputTokens: Int = 0) {
        self.inputTokens = inputTokens
        self.cacheReadTokens = cacheReadTokens
        self.outputTokens = outputTokens
    }

    public var totalTokens: Int { inputTokens + outputTokens }

    /// Percentage of input tokens served from prompt cache (0...100).
    public var cacheHitPercent: Int? {
        let denom = inputTokens + cacheReadTokens
        guard denom > 0, cacheReadTokens > 0 else { return nil }
        return min(100, Int((Double(cacheReadTokens) / Double(denom)) * 100))
    }

    public var formattedSummary: String? {
        guard totalTokens > 0 else { return nil }
        let tokStr = Self.formatCompact(totalTokens)
        if let hit = cacheHitPercent {
            return "Today · \(tokStr) tok · \(hit)% cache"
        }
        return "Today · \(tokStr) tok"
    }

    public static func formatCompact(_ n: Int) -> String {
        if n >= 1_000_000 {
            return String(format: "%.1fM", Double(n) / 1_000_000)
        }
        if n >= 1_000 {
            return String(format: "%.1fK", Double(n) / 1_000)
        }
        return "\(n)"
    }

    public static func scanToday(
        brainRoots: [URL] = AntigravityUsage.defaultBrainRoots(),
        now: Date = Date(),
        calendar: Calendar = .current,
        fileManager: FileManager = .default
    ) -> LocalTokenStats {
        let todayStart = calendar.startOfDay(for: now)
        let isoWithFraction = ISO8601DateFormatter()
        isoWithFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]

        let resourceKeys: Set<URLResourceKey> = [.contentModificationDateKey]
        let plannerNeedle = [UInt8]("\"type\":\"PLANNER_RESPONSE\"".utf8)
        let createdAtNeedle = [UInt8]("\"created_at\":\"".utf8)
        let inputNeedle = [UInt8]("\"input_tokens\":".utf8)
        let cacheNeedle = [UInt8]("\"cache_read_tokens\":".utf8)
        let outputNeedle = [UInt8]("\"output_tokens\":".utf8)

        var inputSum = 0
        var cacheSum = 0
        var outputSum = 0

        func extractInt(in linePtr: UnsafePointer<UInt8>, lineLen: Int, needle: [UInt8]) -> Int {
            guard let raw = memmem(linePtr, lineLen, needle, needle.count) else { return 0 }
            let start = UnsafeRawPointer(raw).assumingMemoryBound(to: UInt8.self).advanced(by: needle.count)
            let remaining = lineLen - (start - linePtr)
            var idx = 0
            while idx < remaining && (start[idx] == 32 || start[idx] == 9) { idx += 1 }
            var value = 0
            var found = false
            while idx < remaining && start[idx] >= 48 && start[idx] <= 57 {
                value = value * 10 + Int(start[idx] - 48)
                found = true
                idx += 1
            }
            return found ? value : 0
        }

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
                      modDate >= todayStart,
                      let data = try? Data(contentsOf: transcriptPath, options: .alwaysMapped)
                else { continue }

                data.withUnsafeBytes { rawBuffer in
                    guard let ptr = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                    let totalBytes = rawBuffer.count
                    var lineStart = 0

                    while lineStart < totalBytes {
                        var lineEnd = lineStart
                        while lineEnd < totalBytes && ptr[lineEnd] != 10 { lineEnd += 1 }
                        let lineLen = lineEnd - lineStart
                        if lineLen > 0 {
                            let linePtr = ptr + lineStart
                            if memmem(linePtr, lineLen, plannerNeedle, plannerNeedle.count) != nil,
                               let rawTime = memmem(linePtr, lineLen, createdAtNeedle, createdAtNeedle.count) {
                                let startOfTime = UnsafeRawPointer(rawTime)
                                    .assumingMemoryBound(to: UInt8.self)
                                    .advanced(by: createdAtNeedle.count)
                                let remaining = lineLen - (startOfTime - linePtr)
                                var timeLen = 0
                                while timeLen < remaining && startOfTime[timeLen] != 34 { timeLen += 1 }
                                if timeLen > 0 {
                                    let dateStr = String(
                                        decoding: UnsafeBufferPointer(start: startOfTime, count: timeLen),
                                        as: UTF8.self
                                    )
                                    if let date = isoWithFraction.date(from: dateStr) ?? isoPlain.date(from: dateStr),
                                       date >= todayStart {
                                        inputSum += extractInt(in: linePtr, lineLen: lineLen, needle: inputNeedle)
                                        cacheSum += extractInt(in: linePtr, lineLen: lineLen, needle: cacheNeedle)
                                        outputSum += extractInt(in: linePtr, lineLen: lineLen, needle: outputNeedle)
                                    }
                                }
                            }
                        }
                        lineStart = lineEnd + 1
                    }
                }
            }
        }

        return LocalTokenStats(inputTokens: inputSum, cacheReadTokens: cacheSum, outputTokens: outputSum)
    }
}
