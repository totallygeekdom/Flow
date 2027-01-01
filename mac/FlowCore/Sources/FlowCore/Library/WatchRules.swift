import Foundation

/// Android Flow's rules for what a view of a video means: what FlowNeuro learns from it, whether
/// it counts as watched and where to resume. Positions and durations are in seconds.
public enum WatchRules {
    /// What leaving a video teaches the recommendations. Nil means nothing.
    public enum Signal: Equatable, Sendable {
        case watched(Double)
        case skipped(Double)
    }

    /// A video (`watchSignalFor` in `WatchSessionTracker.kt`). `furthest` is the furthest point reached.
    public static func videoSignal(furthest: Double, duration: Double) -> Signal? {
        guard duration > 0 else { return nil }
        let fraction = min(max(furthest / duration, 0), 1)
        if fraction < 0.2 && furthest < 10 { return nil }
        return fraction >= 0.2 ? .watched(fraction) : .skipped(fraction)
    }

    /// Past this share a Short is finished (`SHORT_COMPLETE_FRACTION`).
    public static let shortCompleteFraction = 0.9

    /// A Short (`ShortWatchClassifier.kt`). Finishing it counts as a watch; swiping away early is a
    /// skip, after most of it a watch, and in between says nothing.
    public static func shortSignal(furthest: Double, duration: Double) -> Signal? {
        let length = duration > 0 ? duration : max(furthest, 1)
        let position = min(max(furthest, 0), length)
        let fraction = position / length
        if fraction >= shortCompleteFraction { return position < 2 ? .skipped(fraction) : .watched(fraction) }
        if fraction >= 0.6 { return .watched(fraction) }
        if fraction < 0.3 && position < 15 { return .skipped(fraction) }
        return nil
    }

    /// Android's "Mark as watched when" choices (`WatchedThreshold.kt`). The default is almost
    /// finished: at least 90% and no more than a minute left.
    public enum Threshold: String, CaseIterable, Sendable {
        case percent70 = "PERCENT_70", percent75 = "PERCENT_75", percent80 = "PERCENT_80", percent85 = "PERCENT_85"
        case percent90 = "PERCENT_90", percent95 = "PERCENT_95", percent99 = "PERCENT_99"
        case almostFinished = "ALMOST_FINISHED"

        var minFraction: Double {
            switch self {
            case .percent70: 0.70
            case .percent75: 0.75
            case .percent80: 0.80
            case .percent85: 0.85
            case .percent90, .almostFinished: 0.90
            case .percent95: 0.95
            case .percent99: 0.99
            }
        }

        /// The viewer's choice.
        public static var current: Threshold {
            UserDefaults.standard.string(forKey: "watchedThreshold").flatMap(Threshold.init) ?? .almostFinished
        }
    }

    public static func isWatched(fraction: Double, duration: Double?, threshold: Threshold = .current) -> Bool {
        guard fraction >= threshold.minFraction else { return false }
        guard threshold == .almostFinished, let duration, duration > 0 else { return true }
        return (1 - fraction) * duration <= 60
    }

    /// Whether Continue watching and History's Unfinished chip list a video
    /// (`ContinueWatchingRule.isListed`). With `hideWatched` it is finished at the viewer's
    /// threshold, without it past 90%.
    public static func isUnfinished(fraction: Double, duration: Double?, hideWatched: Bool,
                                    threshold: Threshold = .current) -> Bool {
        guard let duration, duration > 0, fraction * 100 >= 3 else { return false }
        return hideWatched ? !isWatched(fraction: fraction, duration: duration, threshold: threshold)
                           : fraction * 100 <= 90
    }

    /// `PlaybackResumePolicy.kt`: resume anything past half a second that isn't at its end.
    public static func resumePosition(saved: Double, duration: Double) -> Double? {
        guard saved > 0.5 else { return nil }
        if duration > 0, duration - saved <= 1.5 || saved >= duration * 0.98 { return nil }
        return saved
    }
}
