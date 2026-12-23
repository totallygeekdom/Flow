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
    @State private var monitor: Any?
    @State private var horizontal: CGFloat = 0
    @State private var vertical: CGFloat = 0
    @State private var lastDx: CGFloat = 0
    @State private var mode = Mode.undecided

    private enum Mode { case undecided, swiping, ignored }

    func body(content: Content) -> some View {
        content
            .onAppear { install() }
            .onDisappear { remove() }
    }

    private func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .otherMouseUp, .swipe]) { event in
            handle(event) ? nil : event
        }
    }

    private func remove() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    /// Returns true when the event was used (it's then not passed on to the page).
    private func handle(_ event: NSEvent) -> Bool {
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
    /// never touched.
    private func trackScroll(_ event: NSEvent) -> Bool {
        guard event.hasPreciseScrollingDeltas else { return false }
        // After the fingers lift, the trackpad keeps sending momentum events: swallow them
        // for a swipe we handled so the page underneath doesn't scroll.
        if event.phase.isEmpty { return mode == .swiping }

        if event.phase.contains(.mayBegin) || event.phase.contains(.began) {
            horizontal = 0
            vertical = 0
            lastDx = 0
            mode = .undecided
        }

        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            let wasSwiping = mode == .swiping
            mode = .undecided
            guard wasSwiping else { return false }
            if appState.swipeOffset > appState.pageWidth * 0.3 || lastDx > 8 {
                appState.completeBack()
            } else {
                appState.cancelBack()
            }
            return true
        }

        // With natural scrolling the delta follows the fingers; otherwise it's flipped.
        let dx = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
        horizontal += dx
        vertical += abs(event.scrollingDeltaY)
        lastDx = dx

        if mode == .undecided, horizontal + vertical > 12 {
            let sideways = horizontal > vertical * 1.5
            if sideways, appState.canGoBack, !appState.isTheaterMode {
                mode = .swiping
                appState.pageWidth = event.window?.contentView?.bounds.width ?? appState.pageWidth
            } else if sideways, appState.isTheaterMode, horizontal > 80 {
                mode = .ignored
                appState.goBack()   // leaving theater mode has nothing to slide
            } else if !sideways {
                mode = .ignored
            }
        }

        if mode == .swiping {
            appState.swipeOffset = min(max(0, horizontal), appState.pageWidth)
            return true
        }
        return false
    }
}

extension View {
    func backGesture(_ appState: AppState) -> some View {
        modifier(BackGesture(appState: appState))
    }
}
