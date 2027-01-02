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
    private static var observer: CFRunLoopObserver?
    private static var hasReportedMiss = false

    static func start() {
        guard observer == nil else { return }
        // AppKit brings the strip back when it rebuilds or reveals the toolbar, also with the
        // video paused and no window saying it updated. So look each time the run loop is about
        // to rest, ahead of Core Animation putting that turn's changes on screen (its observer
        // has order 2000000). Nothing runs while the app is idle, and no timer.
        let watch = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 1_999_999
        ) { _, _ in
            MainActor.assumeIsolated { clearToolbarWindows() }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), watch, .commonModes)
        observer = watch
    }

    private static func clearToolbarWindows() {
        for window in NSApp.windows where window.className.contains("ToolbarFullScreen") {
            guard let root = window.contentView?.superview ?? window.contentView else { continue }
            clear(root)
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
            // Emptied as well as hidden: should AppKit only unhide it, it still paints nothing.
            // A fill on its own isn't cleared again: hidden it paints nothing, and AppKit kept
            // refilling it, which ran this every frame.
            for layer in view.layer?.sublayers ?? [] where layer.name == "NSOpaqueBackstop"
                && (!layer.isHidden || layer.opacity != 0) {
                log.notice("""
                    clearing the opaque backstop of \(name, privacy: .public): hidden \(layer.isHidden) \
                    opacity \(layer.opacity) filled \(layer.backgroundColor != nil)
                    """)
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.isHidden = true
                layer.opacity = 0
                layer.backgroundColor = nil
                CATransaction.commit()
            }
            if backgrounds.contains(name) {
                found = true
                if !view.isHidden || view.alphaValue != 0 {
                    log.notice("hiding \(name, privacy: .public) behind the full screen toolbar")
                    view.isHidden = true
                    view.alphaValue = 0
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
