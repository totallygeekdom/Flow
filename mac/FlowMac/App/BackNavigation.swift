import SwiftUI
import AppKit

/// Goes back on a two-finger swipe right, the mouse's back button, or ⌘[,
/// the same ways Safari and Finder go back.
///
/// SwiftUI has no swipe-back for Mac navigation stacks, so this listens to
/// AppKit events for the whole window with `NSEvent.addLocalMonitorForEvents`.
struct BackNavigation: ViewModifier {
    @Environment(AppState.self) private var appState
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear { install() }
            .onDisappear { if let monitor { NSEvent.removeMonitor(monitor) } }
    }

    private func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .otherMouseUp]) { event in
            switch event.type {
            case .otherMouseUp where event.buttonNumber == 3:
                goBack()
                return nil
            case .scrollWheel:
                trackSwipe(event)
            default:
                break
            }
            return event
        }
    }

    /// Follows a horizontal two-finger swipe, using the user's
    /// "Swipe between pages" trackpad setting like other Mac apps.
    private func trackSwipe(_ event: NSEvent) {
        guard event.phase == .began,
              NSEvent.isSwipeTrackingFromScrollEventsEnabled,
              abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY),
              !appState.path.isEmpty else { return }
        event.trackSwipeEvent(options: [.lockDirection, .clampGestureAmount],
                              dampenAmountThresholdMin: 0, max: 1) { amount, phase, isComplete, _ in
            // A minimum of 0 allows only the "back" direction (a positive amount).
            if isComplete, phase == .ended, amount > 0 {
                DispatchQueue.main.async { goBack() }
            }
        }
    }

    private func goBack() {
        guard !appState.path.isEmpty else { return }
        appState.path.removeLast()
    }
}

extension View {
    func backNavigation() -> some View { modifier(BackNavigation()) }
}
