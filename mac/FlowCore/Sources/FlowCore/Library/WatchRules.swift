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

    /// Android's default "Mark as watched when": almost finished, meaning at least 90% and no
    /// more than a minute left.
    public static func isWatched(fraction: Double, duration: Double?) -> Bool {
        guard fraction >= 0.9 else { return false }
        guard let duration, duration > 0 else { return true }
        return (1 - fraction) * duration <= 60
    }

    /// `PlaybackResumePolicy.kt`: resume anything past half a second that isn't at its end.
    public static func resumePosition(saved: Double, duration: Double) -> Double? {
        guard saved > 0.5 else { return nil }
        if duration > 0, duration - saved <= 1.5 || saved >= duration * 0.98 { return nil }
        return saved
    }
}
