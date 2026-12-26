import AppKit
import os

/// While the video is full screen, its window's toolbar holds only the exit button and the
/// video's title (see VideoLayer), and comes and goes with the player's controls. A real toolbar
/// makes way for the window's buttons as it does on every other page. ContentView makes it
/// dark: SwiftUI writes the window's appearance itself, and fighting it here rewrote it about
/// 140 times in 19 seconds, leaving light gaps for pop-ups to open in.
///
/// `AppState.isVideoFullscreen` alone decides. It was a view's job before, and a page rebuilt
/// while full screen could put the toolbar and the light appearance back on top of the video.
@MainActor
final class FullScreenChrome {
    /// `log show --predicate 'category == "fullscreen"' --last 1h` after a failure.
    private static let log = Logger(subsystem: "io.github.aedev.flow.mac", category: "fullscreen")
    private weak var window: NSWindow?
    private var observers: [NSObjectProtocol] = []
    /// The window's own appearance from before, usually none: it follows the app's.
    private var appearanceBefore: NSAppearance?

    private var titleBefore = NSWindow.TitleVisibility.visible
    private var showsToolbar = true

    nonisolated init() {}

    /// The window showing the app, which a pop-up with the keyboard is not.
    static func appWindow() -> NSWindow? {
        let preferred = [NSApp.keyWindow, NSApp.mainWindow].compactMap { $0 }
        return (preferred + NSApp.windows).first { $0.toolbar != nil && $0.isVisible }
            ?? preferred.first
    }

    func set(_ on: Bool, askedBy: String, window videoWindow: NSWindow?) {
        let target = window ?? videoWindow ?? Self.appWindow()
        let step = on ? "hide" : "restore"
        Self.log.notice("\(step, privacy: .public) asked by \(askedBy, privacy: .public); before \(Self.state(target), privacy: .public)")
        if on { apply(to: target) } else { restore() }
        Self.log.notice("\(step, privacy: .public) done; after \(Self.state(target), privacy: .public)")
    }

    /// With the player's controls. No toolbar means no strip over the video either.
    func showToolbar(_ shown: Bool) {
        showsToolbar = shown
        window?.toolbar?.isVisible = shown
    }

    private static func state(_ window: NSWindow?) -> String {
        guard let window else { return "no window" }
        let toolbar = window.toolbar.map { $0.isVisible ? "shown" : "hidden" } ?? "none"
        let appearance = window.appearance?.name.rawValue ?? "the app's"
        let full = window.styleMask.contains(.fullScreen)
        return "\(window.className) #\(window.windowNumber) toolbar \(toolbar), appearance \(appearance), full screen \(full)"
    }

    private func apply(to target: NSWindow?) {
        guard window == nil, let window = target else { return }
        self.window = window
        appearanceBefore = window.appearance
        titleBefore = window.titleVisibility
        // SwiftUI and AppKit both show the toolbar again when it suits them, as the window
        // finishes going full screen for one. So it is checked after every update.
        observers = [NSWindow.didEnterFullScreenNotification, NSWindow.didUpdateNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.hold() }
            }
        }
        window.toolbar?.isVisible = showsToolbar
        hold()
    }

    /// Changes only what has drifted: this runs often.
    private func hold() {
        guard let window else { return }
        // The window's own title would show beside the one with the channel's name.
        if window.titleVisibility != .hidden {
            Self.log.notice("hiding the window title")
            window.titleVisibility = .hidden
        }
        // Only ever hidden from here: the app lock hides it too, and that must stand.
        guard !showsToolbar, window.toolbar?.isVisible == true else { return }
        Self.log.notice("putting back; was \(Self.state(window), privacy: .public)")
        window.toolbar?.isVisible = false
    }

    private func restore() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard let window else { return }
        self.window = nil
        window.toolbar?.isVisible = true
        window.titleVisibility = titleBefore
        // SwiftUI can leave a window dark after the preference goes. Once, after it has had
        // its turn, unless full screen is on again by then.
        let before = appearanceBefore
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                if self?.window == nil { window.appearance = before }
            }
        }
    }
}
