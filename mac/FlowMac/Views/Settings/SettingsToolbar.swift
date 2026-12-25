import AppKit
import SwiftUI

/// macOS gives a `Settings` window the "preference" toolbar style, made for a row of tabs: it
/// centers every toolbar button on a second row under the title. With a sidebar that left the
/// Back button on its own line and doubled the title bar. This gives the window the ordinary
/// style, as System Settings has: Back at the leading edge, on the same row as the title.
struct SettingsToolbarStyle: NSViewRepresentable {
    private final class Probe: NSView {
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard let window else { return }
            apply(to: window)
            // SwiftUI puts its own style back when it rebuilds the toolbar, so check after each update.
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didUpdateNotification, object: window, queue: .main
            ) { [weak self] notification in
                guard let window = notification.object as? NSWindow else { return }
                MainActor.assumeIsolated { self?.apply(to: window) }
            }
        }

        private func apply(to window: NSWindow) {
            if window.toolbarStyle != .unified { window.toolbarStyle = .unified }
        }
    }

    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ view: NSView, context: Context) {}
}
