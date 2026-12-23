import Foundation

/// Decides whether a two-finger trackpad swipe means "go back". The app feeds it each
/// scroll event's movement; it says so once, when the swipe has travelled far enough to
/// the right while staying mostly sideways (so normal vertical scrolling never goes back).
public struct BackSwipeTracker: Equatable, Sendable {
    /// Points the fingers must travel sideways.
    public var threshold: Double
    /// How much more sideways than vertical the swipe has to be.
    public var sidewaysRatio: Double
    private var horizontal = 0.0
    private var vertical = 0.0
    private var fired = false

    public init(threshold: Double = 60, sidewaysRatio: Double = 1.5) {
        self.threshold = threshold
        self.sidewaysRatio = sidewaysRatio
    }

    /// A new gesture: forget the last one.
    public mutating func begin() {
        horizontal = 0
        vertical = 0
        fired = false
    }

    /// Adds one event (`dx` positive = toward the right, following the fingers).
    /// Returns true exactly once per gesture, when it first counts as a back swipe.
    public mutating func add(dx: Double, dy: Double) -> Bool {
        horizontal += dx
        vertical += abs(dy)
        guard !fired, horizontal > threshold, horizontal > vertical * sidewaysRatio else { return false }
        fired = true
        return true
    }
}
