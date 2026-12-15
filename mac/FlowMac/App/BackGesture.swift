import AppKit
import SwiftUI

/// Goes back a page with the gestures Mac users expect: a two-finger swipe
/// right on the trackpad (or a Magic Mouse swipe), and the back button on
/// mice that have one. ⌘[ is in the Go menu.
///
/// `NavigationStack` doesn't do this on macOS, so we watch the window's
/// events ourselves.
struct BackGesture: ViewModifier {
    let appState: AppState
    @State private var monitor: Any?
    @State private var horizontal: CGFloat = 0
    @State private var vertical: CGFloat = 0
    @State private var didTrigger = false

    /// How far (in points) the fingers must travel sideways to count.
    private let threshold: CGFloat = 90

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

    /// Returns true when the event was used to go back.
    private func handle(_ event: NSEvent) -> Bool {
        switch event.type {
        case .otherMouseUp where event.buttonNumber == 3:
            // Button 4 on most mice ("back"); AppKit counts from 0.
            return back()
        case .swipe where event.deltaX > 0:
            // Three-finger "swipe between pages", if the user set that.
            return back()
        case .scrollWheel:
            trackScroll(event)
            return false
        default:
            return false
        }
    }

    /// Two-finger swipes arrive as scroll events. Add up one gesture's
    /// movement and go back once it travels far enough to the right while
    /// staying mostly sideways, so ordinary vertical scrolling never triggers it.
    private func trackScroll(_ event: NSEvent) {
        guard event.hasPreciseScrollingDeltas else { return }
        if event.phase.contains(.began) {
            horizontal = 0
            vertical = 0
            didTrigger = false
        }
        guard event.phase.contains(.changed) || event.phase.contains(.began) else { return }

        // With natural scrolling the delta follows the fingers; otherwise it's flipped.
        let dx = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
        horizontal += dx
        vertical += abs(event.scrollingDeltaY)

        if !didTrigger, horizontal > threshold, horizontal > vertical * 2 {
            didTrigger = back()
        }
    }

    private func back() -> Bool {
        guard appState.canGoBack || appState.isTheaterMode else { return false }
        withAnimation { appState.goBack() }
        return true
    }
}

extension View {
    func backGesture(_ appState: AppState) -> some View {
        modifier(BackGesture(appState: appState))
    }
}
