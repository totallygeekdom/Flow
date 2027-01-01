import Foundation

/// One trackpad scroll event, reduced to what the back swipe needs. The app builds these
/// from `NSEvent`; tests build them by hand.
public struct ScrollSample: Sendable {
    public struct Phase: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let mayBegin = Phase(rawValue: 1)
        public static let began = Phase(rawValue: 2)
        public static let changed = Phase(rawValue: 4)
        public static let ended = Phase(rawValue: 8)
        public static let cancelled = Phase(rawValue: 16)
    }

    public var phase: Phase
    public var momentumPhase: Phase
    /// Movement already turned so that positive means "toward the right, following the fingers".
    public var dx: Double
    public var dy: Double
    public var isPrecise: Bool

    public init(phase: Phase = [], momentumPhase: Phase = [], dx: Double = 0, dy: Double = 0, isPrecise: Bool = true) {
        self.phase = phase
        self.momentumPhase = momentumPhase
        self.dx = dx
        self.dy = dy
        self.isPrecise = isPrecise
    }
}

/// The interactive "swipe right to go back" logic: decides whether a two-finger gesture is a
/// back swipe, drags the page along with it, and on release either finishes or cancels.
/// It knows nothing about AppKit or SwiftUI, so it can be tested with made-up events.
public final class BackSwipeEngine {
    public enum Mode: Equatable, Sendable { case undecided, swiping, ignored }

    // What the app tells the engine, and how the engine acts on the app.
    public var canGoBack: () -> Bool = { false }
    public var isTheaterMode: () -> Bool = { false }
    public var pageWidth: () -> Double = { 900 }
    public var setOffset: (Double) -> Void = { _ in }
    public var complete: () -> Void = {}
    public var cancel: () -> Void = {}
    public var leaveTheaterMode: () -> Void = {}
    /// Called with a short line about each decision, for the log.
    public var log: (String) -> Void = { _ in }

    public private(set) var mode = Mode.undecided
    private var horizontal = 0.0
    private var vertical = 0.0
    private var offset = 0.0
    private var recentDx: [Double] = []
    private var swallowMomentum = false

    public init() {}

    /// Something took the gesture away mid-swipe (a menu, a sheet, another app), so its end may
    /// never be reported. The page goes back where it was, and the rest of the gesture is left alone.
    public func interrupt(_ reason: String) {
        guard mode == .swiping else { return }
        mode = .ignored
        swallowMomentum = false
        log("interrupted: \(reason) (offset \(Int(offset)))")
        cancel()
    }

    /// No scroll events for a long while in mid-swipe. The page goes back, but the fingers may
    /// only be resting, so moving them again starts the swipe over.
    public func stall() {
        guard mode == .swiping else { return }
        mode = .undecided
        horizontal = 0
        vertical = 0
        offset = 0
        recentDx = []
        log("stalled: no events")
        cancel()
    }

    /// Returns true when the event was used and must not reach the page.
    /// `startsOverSidewaysScroller` says whether the pointer, when the gesture began, was over
    /// a row that scrolls sideways and isn't at its start.
    public func process(_ sample: ScrollSample, startsOverSidewaysScroller: @autoclosure () -> Bool) -> Bool {
        guard sample.isPrecise else { return false }

        // After the fingers lift, momentum events keep coming: swallow them for a swipe we handled.
        if sample.phase.isEmpty {
            if sample.momentumPhase.contains(.ended) || sample.momentumPhase.contains(.cancelled) {
                defer { swallowMomentum = false }
                return swallowMomentum
            }
            return swallowMomentum || mode == .swiping
        }

        if sample.phase.contains(.mayBegin) || sample.phase.contains(.began) {
            // The last swipe was never ended.
            interrupt("a new gesture")
            horizontal = 0
            vertical = 0
            offset = 0
            recentDx = []
            swallowMomentum = false
            let blocked = startsOverSidewaysScroller()
            mode = blocked ? .ignored : .undecided
            log("gesture start: \(blocked ? "ignored (sideways scroller under pointer)" : "undecided"), canGoBack=\(canGoBack()), theater=\(isTheaterMode())")
        }

        if sample.phase.contains(.ended) || sample.phase.contains(.cancelled) {
            let wasSwiping = mode == .swiping
            mode = .undecided
            guard wasSwiping else { return false }
            swallowMomentum = true
            let flick = recentDx.suffix(3).reduce(0, +) / Double(max(1, min(3, recentDx.count)))
            if offset > pageWidth() * 0.3 || flick > 8 {
                log("release: complete (offset \(Int(offset)), flick \(Int(flick)))")
                complete()
            } else {
                log("release: cancel (offset \(Int(offset)), flick \(Int(flick)))")
                cancel()
            }
            return true
        }

        horizontal += sample.dx
        vertical += abs(sample.dy)
        recentDx.append(sample.dx)

        if mode == .undecided, horizontal + vertical > 12 {
            let sideways = horizontal > vertical * 1.5
            if sideways, canGoBack(), !isTheaterMode() {
                mode = .swiping
                log("decided: swiping (h \(Int(horizontal)), v \(Int(vertical)))")
            } else if sideways, isTheaterMode() {
                // Leaving theater mode has nothing to slide, so wait for a clear swipe first.
                if horizontal > 80 {
                    mode = .ignored
                    log("decided: leave theater mode")
                    leaveTheaterMode()
                }
            } else if !sideways {
                mode = .ignored
                log("decided: ignored, not sideways (h \(Int(horizontal)), v \(Int(vertical)))")
            } else {
                mode = .ignored
                log("decided: ignored, sideways but canGoBack=\(canGoBack()) theater=\(isTheaterMode())")
            }
        }

        if mode == .swiping {
            offset = min(max(0, horizontal), pageWidth())
            setOffset(offset)
            return true
        }
        return false
    }
}
