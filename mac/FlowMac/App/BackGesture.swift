import AppKit
import SwiftUI

/// Goes back a page with the gestures Mac users expect: a two-finger swipe right on the
/// trackpad (or a Magic Mouse swipe), and the back button on mice that have one. ⌘[ is in
/// the Go menu.
///
/// `NavigationStack` doesn't do this on macOS, so we watch the window's events ourselves.
/// The trackpad swipe is interactive: the page follows your fingers (`appState.swipeOffset`,
/// which `ContentView` turns into a slide with the previous page underneath), slides away
/// if you let go past a third of the way or while still flicking, and springs back if not.
struct BackGesture: ViewModifier {
    let appState: AppState
    /// Plain reference storage: changing it on every scroll event must not redraw the app.
    private final class Box {
        var monitor: Any?
        weak var window: NSWindow?
        var horizontal: CGFloat = 0
        var vertical: CGFloat = 0
        var recentDx: [CGFloat] = []
        var swallowMomentum = false
        var mode = Mode.undecided
    }

    private enum Mode { case undecided, swiping, ignored }

    @State private var box = Box()

    func body(content: Content) -> some View {
        content
            .background(WindowReader { box.window = $0 })
            .onAppear { install() }
            .onDisappear { remove() }
    }

    private func install() {
        guard box.monitor == nil else { return }
        box.monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .otherMouseUp, .swipe]) { event in
            handle(event) ? nil : event
        }
    }

    private func remove() {
        if let monitor = box.monitor { NSEvent.removeMonitor(monitor) }
        box.monitor = nil
    }

    /// Returns true when the event was used (it's then not passed on to the page).
    private func handle(_ event: NSEvent) -> Bool {
        // Every window has its own monitor; only the one that owns the event may act.
        guard let window = box.window, event.window === window else { return false }
        switch event.type {
        case .otherMouseUp where event.buttonNumber == 3:
            // Button 4 on most mice ("back"); AppKit counts from 0.
            return back(event)
        case .swipe where event.deltaX > 0:
            // Three-finger "swipe between pages", if the user set that.
            return back(event)
        case .scrollWheel:
            return trackScroll(event)
        default:
            return false
        }
    }

    private func back(_ event: NSEvent) -> Bool {
        guard appState.canGoBack || appState.isTheaterMode else { return false }
        appState.pageWidth = event.window?.contentView?.bounds.width ?? appState.pageWidth
        appState.completeBack()
        return true
    }

    /// Two-finger swipes arrive as scroll events. Once a gesture has clearly gone sideways
    /// (and to the right) the page is dragged along with it; plain vertical scrolling is
    /// never touched, and neither is a row you're scrolling sideways (a shelf, the chapter
    /// strip) until it's back at its start.
    private func trackScroll(_ event: NSEvent) -> Bool {
        guard event.hasPreciseScrollingDeltas else { return false }
        // After the fingers lift, the trackpad keeps sending momentum events: swallow them
        // for a swipe we handled so the page underneath doesn't scroll.
        if event.phase.isEmpty {
            if event.momentumPhase.contains(.ended) || event.momentumPhase.contains(.cancelled) {
                defer { box.swallowMomentum = false }
                return box.swallowMomentum
            }
            return box.swallowMomentum || box.mode == .swiping
        }

        if event.phase.contains(.mayBegin) || event.phase.contains(.began) {
            box.horizontal = 0
            box.vertical = 0
            box.recentDx = []
            box.swallowMomentum = false
            box.mode = Self.isOverSidewaysScrollView(event) ? .ignored : .undecided
        }

        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            let wasSwiping = box.mode == .swiping
            box.mode = .undecided
            guard wasSwiping else { return false }
            box.swallowMomentum = true
            // The last few movements say whether the fingers were still flicking right.
            let flick = box.recentDx.suffix(3).reduce(0, +) / CGFloat(max(1, min(3, box.recentDx.count)))
            if appState.swipeOffset > appState.pageWidth * 0.3 || flick > 8 {
                appState.completeBack()
            } else {
                appState.cancelBack()
            }
            return true
        }

        // With natural scrolling the delta follows the fingers; otherwise it's flipped.
        let dx = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
        box.horizontal += dx
        box.vertical += abs(event.scrollingDeltaY)
        box.recentDx.append(dx)

        if box.mode == .undecided, box.horizontal + box.vertical > 12 {
            let sideways = box.horizontal > box.vertical * 1.5
            if sideways, appState.canGoBack, !appState.isTheaterMode {
                box.mode = .swiping
                appState.pageWidth = event.window?.contentView?.bounds.width ?? appState.pageWidth
            } else if sideways, appState.isTheaterMode, box.horizontal > 80 {
                box.mode = .ignored
                appState.goBack()   // leaving theater mode has nothing to slide
            } else if !sideways {
                box.mode = .ignored
            }
        }

        if box.mode == .swiping {
            appState.swipeOffset = min(max(0, box.horizontal), appState.pageWidth)
            return true
        }
        return false
    }

    /// True when the pointer is over a row that scrolls sideways and isn't at its start yet,
    /// so the swipe belongs to that row (like Safari).
    private static func isOverSidewaysScrollView(_ event: NSEvent) -> Bool {
        guard let root = event.window?.contentView,
              var view = root.hitTest(root.convert(event.locationInWindow, from: nil)) else { return false }
        while true {
            if let scroll = view as? NSScrollView, let document = scroll.documentView,
               document.frame.width > scroll.contentView.bounds.width + 1 {
                return scroll.contentView.bounds.origin.x > 1
            }
            guard let parent = view.superview else { return false }
            view = parent
        }
    }
}

/// Gives the modifier its window, so each window's gesture ignores the others' events.
private struct WindowReader: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { onWindow(view.window) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { onWindow(view.window) }
    }
}

extension View {
    func backGesture(_ appState: AppState) -> some View {
        modifier(BackGesture(appState: appState))
    }
}
