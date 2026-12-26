import AppKit
import SwiftUI

/// Remembers the size of the Settings window.
struct SettingsWindowSize: NSViewRepresentable {
    static let minimumSize = CGSize(width: 700, height: 460)
    private static let sizeKey = "settingsWindowSize"

    private final class Probe: NSView {
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            // After SwiftUI has given the window its first size, or that would replace the saved one.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window, self.observer == nil else { return }
                self.restoreSize(of: window)
                self.observer = NotificationCenter.default.addObserver(
                    forName: NSWindow.didEndLiveResizeNotification, object: window, queue: .main
                ) {
                    guard let window = $0.object as? NSWindow else { return }
                    MainActor.assumeIsolated {
                        UserDefaults.standard.set(NSStringFromSize(window.frame.size), forKey: sizeKey)
                    }
                }
            }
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
