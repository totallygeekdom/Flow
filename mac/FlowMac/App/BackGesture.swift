import AppKit
import FlowCore
import os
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
    @State private var box = Box()

    /// Plain reference storage: changing it on every scroll event must not redraw the app.
    private final class Box {
        var monitor: Any?
        var observers: [NSObjectProtocol] = []
        var watchdog: DispatchWorkItem?
        weak var window: NSWindow?
        let engine = BackSwipeEngine()
    }

    private static let logger = Logger(subsystem: "io.github.aedev.flow.mac", category: "backswipe")

    func body(content: Content) -> some View {
        content
            .background(WindowReader { window in
                box.window = window
                Self.logger.notice("window \(window == nil ? "lost" : "captured", privacy: .public)")
            })
            .onAppear { install() }
            .onDisappear { remove() }
    }

    private func install() {
        guard box.monitor == nil else { return }
        let engine = box.engine
        let appState = appState
        engine.canGoBack = { appState.canGoBack && !appState.isFinishingBack }
        engine.isTheaterMode = { appState.isTheaterMode || appState.isVideoFullscreen }
        engine.pageWidth = { Double(appState.pageWidth) }
        engine.setOffset = { appState.dragPage(to: CGFloat($0)) }
        engine.complete = { appState.completeBack() }
        engine.cancel = { appState.cancelBack() }
        engine.leaveTheaterMode = { appState.goBack() }
        engine.log = { line in Self.logger.notice("\(line, privacy: .public)") }
        Self.logger.notice("back gesture installed")

        box.monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.scrollWheel, .otherMouseUp, .swipe, .leftMouseDown, .rightMouseDown]
        ) { event in
            handle(event) ? nil : event
        }
        // A menu runs its own event loop, and another app or window takes the events with it:
        // either way the swipe's end never gets here. Mission Control and the rest that none of
        // these catch are left to the watchdog.
        let interruptions: [(Notification.Name, String)] = [
            (NSMenu.didBeginTrackingNotification, "a menu"),
            (NSWindow.didResignKeyNotification, "another window"),
            (NSWindow.willBeginSheetNotification, "a sheet"),
            (NSApplication.didResignActiveNotification, "another app"),
        ]
        box.observers = interruptions.map { name, reason in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak box] note in
                // Only this window's sheets and focus.
                if let window = note.object as? NSWindow, window !== box?.window { return }
                engine.interrupt(reason)
            }
        }
    }

    private func remove() {
        if let monitor = box.monitor { NSEvent.removeMonitor(monitor) }
        box.monitor = nil
        box.observers.forEach { NotificationCenter.default.removeObserver($0) }
        box.observers = []
        box.watchdog?.cancel()
    }

    /// In case the scroll events just stop. Long, as fingers resting mid-swipe send none either.
    private func watch() {
        box.watchdog?.cancel()
        box.watchdog = nil
        guard box.engine.mode == .swiping else { return }
        let engine = box.engine
        let work = DispatchWorkItem { engine.stall() }
        box.watchdog = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    /// Returns true when the event was used (it's then not passed on to the page).
    private func handle(_ event: NSEvent) -> Bool {
        // Every window has its own monitor; only the one that owns the event may act. If the
        // window hasn't been found yet, don't drop the gesture over it: accept the event.
        if let window = box.window {
            guard event.window === window else { return false }
        } else if event.window?.contentView == nil {
            return false
        }
        switch event.type {
        case .leftMouseDown, .rightMouseDown:
            // The click goes on to what's under it.
            box.engine.interrupt("a click")
            return false
        case .otherMouseUp where event.buttonNumber == 3:
            // Button 4 on most mice ("back"); AppKit counts from 0.
            return back(event)
        case .swipe where event.deltaX > 0:
            // Three-finger "swipe between pages", if the user set that.
            return back(event)
        case .scrollWheel:
            guard appState.miniPlayerTakesScroll?(event) != true else { return false }
            // With natural scrolling the delta follows the fingers; otherwise it's flipped.
            let dx = event.isDirectionInvertedFromDevice ? event.scrollingDeltaX : -event.scrollingDeltaX
            let sample = ScrollSample(
                phase: Self.phase(event.phase),
                momentumPhase: Self.phase(event.momentumPhase),
                dx: Double(dx),
                dy: Double(event.scrollingDeltaY),
                isPrecise: event.hasPreciseScrollingDeltas
            )
            let used = box.engine.process(sample, startsOverSidewaysScroller: Self.isOverSidewaysScrollView(event))
            watch()
            return used
        default:
            return false
        }
    }

    private func back(_ event: NSEvent) -> Bool {
        guard appState.canGoBack || appState.isTheaterMode || appState.isVideoFullscreen else { return false }
        appState.completeBack()
        return true
    }

    private static func phase(_ phase: NSEvent.Phase) -> ScrollSample.Phase {
        var result: ScrollSample.Phase = []
        if phase.contains(.mayBegin) { result.insert(.mayBegin) }
        if phase.contains(.began) { result.insert(.began) }
        if phase.contains(.changed) { result.insert(.changed) }
        if phase.contains(.ended) { result.insert(.ended) }
        if phase.contains(.cancelled) { result.insert(.cancelled) }
        return result
    }

    /// True when the pointer is over a row that scrolls sideways and isn't at its start yet,
    /// so the swipe belongs to that row (like Safari).
    private static func isOverSidewaysScrollView(_ event: NSEvent) -> Bool {
        // `hitTest` wants the point in the *superview's* coordinates. SwiftUI's views count
        // from the top, so converting into `root` itself looked at the mirrored height.
        guard let root = event.window?.contentView, let frame = root.superview,
              var view = root.hitTest(frame.convert(event.locationInWindow, from: nil)) else { return false }
        while true {
            if let scroll = view as? NSScrollView, let document = scroll.documentView,
               document.frame.width > scroll.contentView.bounds.width + 1 {
                return scroll.contentView.bounds.origin.x + scroll.contentInsets.left > 1
            }
            guard let parent = view.superview else { return false }
            view = parent
        }
    }
}

/// Gives the modifier its window, so each window's gesture ignores the others' events.
private struct WindowReader: NSViewRepresentable {
    let onWindow: (NSWindow?) -> Void

    /// Reports the window at the moment the view is put into one. (Reading `view.window`
    /// right after creating the view can be too early, leaving it nil for good.)
    private final class Probe: NSView {
        var onWindow: ((NSWindow?) -> Void)?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindow?(window)
        }
    }

    func makeNSView(context: Context) -> NSView {
        let view = Probe()
        view.onWindow = onWindow
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

extension View {
    func backGesture(_ appState: AppState) -> some View {
        modifier(BackGesture(appState: appState))
    }
}
