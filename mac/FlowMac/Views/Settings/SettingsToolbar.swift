import AppKit
import SwiftUI

/// Adjusts the window macOS makes for a `Settings` scene, which SwiftUI has no modifiers for.
///
/// - Toolbar: it gets the "preference" style, made for a row of tabs, which centers every
///   toolbar button on a second row under the title. With a sidebar that left the Back button on
///   its own line. This gives it the ordinary style, as System Settings has.
/// - Size: it isn't resizable, whatever `windowResizability` and the content's frame allow. This
///   makes it resizable, keeps it from getting smaller than the layout, and remembers its size.
struct SettingsWindowStyle: NSViewRepresentable {
    static let minimumSize = CGSize(width: 700, height: 460)
    private static let sizeKey = "settingsWindowSize"

    private final class Probe: NSView {
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            apply(to: window)
            // SwiftUI puts its own style back when it rebuilds the window's parts, so check after each update.
            observe(NSWindow.didUpdateNotification, window) { [weak self] in self?.apply(to: $0) }
            // After SwiftUI has given the window its first size, or that would replace the saved one.
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, window === self.window else { return }
                self.restoreSize(of: window)
                self.observe(NSWindow.didEndLiveResizeNotification, window) {
                    UserDefaults.standard.set(NSStringFromSize($0.frame.size), forKey: sizeKey)
                }
            }
        }

        private func observe(_ name: Notification.Name, _ window: NSWindow,
                             _ act: @escaping @MainActor (NSWindow) -> Void) {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) {
                guard let window = $0.object as? NSWindow else { return }
                MainActor.assumeIsolated { act(window) }
            })
        }

        private func apply(to window: NSWindow) {
            if window.toolbarStyle != .unified { window.toolbarStyle = .unified }
            if !window.styleMask.contains(.resizable) { window.styleMask.insert(.resizable) }
            if window.contentMinSize != minimumSize { window.contentMinSize = minimumSize }
            let unlimited = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
            if window.contentMaxSize != unlimited { window.contentMaxSize = unlimited }
        }

        private func restoreSize(of window: NSWindow) {
            guard let saved = UserDefaults.standard.string(forKey: sizeKey) else { return }
            var size = NSSizeFromString(saved)
            guard size.width >= minimumSize.width, size.height >= minimumSize.height else { return }
            // A size saved on a bigger screen still has to fit this one.
            if let screen = window.screen?.visibleFrame.size {
                size = CGSize(width: min(size.width, screen.width), height: min(size.height, screen.height))
            }
            var frame = window.frame
            // The title bar stays where it is.
            frame.origin.y += frame.height - size.height
            frame.size = size
            window.setFrame(window.constrainFrameRect(frame, to: window.screen), display: true)
        }
    }

    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ view: NSView, context: Context) {}
}

/// Keeps a page's rows from stretching across a wide window: past this width the space goes into
/// the margins, and the whole page still scrolls.
struct ReadableSettingsWidth: ViewModifier {
    private static let widest: CGFloat = 720
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        let spare = (width - Self.widest) / 2
        content
            .contentMargins(.horizontal, spare > 0 ? spare : nil, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    }
}
