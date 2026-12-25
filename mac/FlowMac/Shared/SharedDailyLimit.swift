import Foundation
import FlowShared

/// Android's daily limit. See FlowDailyLimit in mac/SharedCore.
enum DailyLimit {
    enum Event { case warn, reached }

    /// The local day's number, which the count starts over on.
    private static var today: Int64 {
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: Date(timeIntervalSince1970: 0), to: Date()).day ?? 0
        return Int64(days)
    }

    static func played(_ duration: Swift.Duration) -> Event? {
        let parts = duration.components
        let milliseconds = parts.seconds * 1000 + parts.attoseconds / 1_000_000_000_000_000
        switch FlowDailyLimit.shared.played(playedMs: milliseconds, today: today) {
        case "WARN": return .warn
        case "REACHED": return .reached
        default: return nil
        }
    }

    static var playedToday: Swift.Duration { .milliseconds(FlowDailyLimit.shared.playedTodayMs(today: today)) }
    static func keepWatching() { FlowDailyLimit.shared.keepWatching(today: today) }

    static func changeNeedsWait(enabled: Bool, minutes: Int) -> Bool {
        FlowDailyLimit.shared.changeNeedsWait(nextEnabled: enabled, nextMinutes: Int32(minutes), today: today)
    }

    static var minuteChoices: [Int] { FlowDailyLimit.shared.minuteChoices.map { Int(truncating: $0) } }
    static var waitSeconds: Int { Int(FlowDailyLimit.shared.waitSeconds) }

    /// "1 h 30 min", "45 min".
    static func label(minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return "\(rest) min" }
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }
}
