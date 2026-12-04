import Foundation

/// Computes time-elapsed pace and projected time-to-empty for a rate-limit window.
public struct WindowPace: Equatable, Sendable {
    /// Fraction of the window's total duration that has elapsed (0...1).
    public let elapsedFraction: Double
    /// True when usage is running noticeably ahead of elapsed time.
    public let isAheadOfPace: Bool
    /// Estimated time until 100% at the current burn rate, when burning fast enough to exhaust before reset.
    public let estimatedRunout: TimeInterval?

    public static func duration(for label: String) -> TimeInterval? {
        switch label {
        case "5 hours": 5 * 3600
        case "Week": 7 * 86_400
        case "Today": 24 * 3600
        default: nil
        }
    }

    public static func compute(
        for window: LimitWindow,
        now: Date = Date()
    ) -> WindowPace? {
        guard let resetsAt = window.resetsAt,
              let total = duration(for: window.label),
              total > 0
        else { return nil }

        let remaining = resetsAt.timeIntervalSince(now)
        guard remaining > 0, remaining <= total else { return nil }

        let elapsed = total - remaining
        let elapsedFraction = min(max(elapsed / total, 0), 1)
        let usedFraction = min(max(window.percent / 100, 0), 1)

        let isAhead = elapsedFraction >= 0.05 && usedFraction > elapsedFraction * 1.15 && window.percent >= 20
        var runout: TimeInterval?
        if isAhead && usedFraction < 1.0 && elapsed > 0 {
            let rate = usedFraction / elapsed // fraction per second
            let projected = (1.0 - usedFraction) / rate
            if projected < remaining {
                runout = projected
            }
        }

        return WindowPace(
            elapsedFraction: elapsedFraction,
            isAheadOfPace: isAhead,
            estimatedRunout: runout
        )
    }

    public var helpText: String {
        if let runout = estimatedRunout {
            return "Burning ahead of pace — est. limit in \(Self.formatDuration(runout))"
        }
        if isAheadOfPace {
            return "Ahead of pace (\(Int(elapsedFraction * 100))% of window elapsed)"
        }
        return "On pace (\(Int(elapsedFraction * 100))% of window elapsed)"
    }

    private static func formatDuration(_ seconds: TimeInterval) -> String {
        let mins = max(1, Int(seconds / 60))
        if mins < 60 { return "\(mins)m" }
        let hours = mins / 60
        let remMins = mins % 60
        if hours < 24 {
            return remMins > 0 ? "\(hours)h \(remMins)m" : "\(hours)h"
        }
        let days = hours / 24
        let remHours = hours % 24
        return remHours > 0 ? "\(days)d \(remHours)h" : "\(days)d"
    }
}
