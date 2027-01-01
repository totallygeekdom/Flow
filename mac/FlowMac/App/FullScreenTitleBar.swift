import AppKit
import SwiftUI
import os

/// Lets the page's blur reach the top of the screen. In full screen macOS moves the toolbar into a
/// window of its own and paints an opaque strip behind it there, which `toolbarBackgroundVisibility`
/// doesn't reach, so the page under it was covered by a flat dark band.
///
/// There is no public setting for that strip. This hides it by its AppKit class name: should a
/// later macOS rename those classes, the band comes back and nothing else changes.
@MainActor
enum FullScreenTitleBar {
    /// `log show --predicate 'category == "fullscreen"' --last 1h` after a failure.
    private static let log = Logger(subsystem: "io.github.aedev.flow.mac", category: "fullscreen")
    private static let backgrounds: Set<String> = ["NSTitlebarBackgroundView", "_NSTitlebarDecorationView"]
    private static var observer: NSObjectProtocol?
    private static var hasReportedMiss = false

    static func start() {
        guard observer == nil else { return }
        // After every update, as AppKit brings the strip back when it rebuilds the toolbar.
        observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didUpdateNotification, object: nil, queue: .main
        ) { notification in
            MainActor.assumeIsolated {
                guard let window = notification.object as? NSWindow,
                      window.className.contains("ToolbarFullScreen"),
                      let root = window.contentView?.superview ?? window.contentView else { return }
                clear(root)
            }
        }
    }

    private static func clear(_ root: NSView) {
        var views = [root]
        var names: [String] = []
        var found = false
        while let view = views.popLast() {
            let name = view.className
            names.append(name)
            // A bare layer rather than a view, and what still painted the strip with the views
            // below hidden.
            for layer in view.layer?.sublayers ?? [] where layer.name == "NSOpaqueBackstop" && !layer.isHidden {
                log.notice("hiding the opaque backstop of \(name, privacy: .public)")
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.isHidden = true
                CATransaction.commit()
            }
            if backgrounds.contains(name) {
                found = true
                if !view.isHidden {
                    log.notice("hiding \(name, privacy: .public) behind the full screen toolbar")
                    view.isHidden = true
                }
            } else {
                views.append(contentsOf: view.subviews)
            }
        }
        if !found, !hasReportedMiss {
            hasReportedMiss = true
            log.notice("no title bar background among \(names.joined(separator: " "), privacy: .public)")
        }
    }
}

/// Turns off the line AppKit draws under the title bar, which showed between a page's title and
/// the chips or tabs pinned below it. The window's setting overrides the split view columns' own.
struct NoTitleBarSeparator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { SeparatorView() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class SeparatorView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.titlebarSeparatorStyle = .none
        }
    }
}
