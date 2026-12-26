import SwiftUI

extension View {
    /// For a page that hides its toolbar background: keeps the title bar see-through in a full
    /// screen window too.
    func clearTitleBarInFullScreen() -> some View {
        background(FullScreenTitleBar())
    }
}

/// In full screen AppKit moves the toolbar into a window of its own, which paints an opaque
/// background whatever the page asked for. There is no setting for it, so this fades AppKit's
/// background views while the page is up. They're found by name: if a later macOS renames them,
/// full screen just gets the dark strip back.
private struct FullScreenTitleBar: NSViewRepresentable {
    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) {}

    final class Watcher: NSView {
        /// Pages on screen that want the clear title bar.
        private static var pages = 0
        private static var observer: NSObjectProtocol?
        private var counted = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let shown = window != nil
            guard shown != counted else { return }
            counted = shown
            Self.pages += shown ? 1 : -1
            if Self.pages > 0, Self.observer == nil {
                // AppKit makes the toolbar window, and repaints it, when it likes.
                Self.observer = NotificationCenter.default.addObserver(
                    forName: NSWindow.didUpdateNotification, object: nil, queue: .main
                ) { note in
                    // Every window reports here on every event, so only the toolbar's own counts.
                    MainActor.assumeIsolated {
                        if let window = note.object as? NSWindow { Watcher.clear(window) }
                    }
                }
            } else if Self.pages == 0, let observer = Self.observer {
                NotificationCenter.default.removeObserver(observer)
                Self.observer = nil
            }
            Self.apply()
        }

        private static func apply() {
            NSApp.windows.forEach(clear)
        }

        private static func clear(_ window: NSWindow) {
            guard window.className.contains("ToolbarFullScreenWindow"),
                  let frame = window.contentView?.superview else { return }
            fade(frame, to: pages > 0 ? 0 : 1)
        }

        private static func fade(_ view: NSView, to alpha: CGFloat) {
            if view.className == "NSTitlebarBackgroundView" {
                if view.alphaValue != alpha { view.alphaValue = alpha }
                return
            }
            for child in view.subviews { fade(child, to: alpha) }
        }
    }
}
