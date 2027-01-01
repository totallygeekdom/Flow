import AppKit
import SwiftUI
import os

/// Says where the window's red, yellow and green buttons are while macOS has them showing over a
/// full screen video, so the player's own controls can make room. Nil while they're away.
///
/// AppKit slides them in when the pointer reaches the top of the screen and posts nothing about
/// it, so this looks ten times a second, only while the full screen controls exist.
struct WindowButtonsReader: NSViewRepresentable {
    /// Distances from the window's left and top edges.
    struct Place: Equatable {
        var right: CGFloat
        var middle: CGFloat
    }

    let changed: (Place?) -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) { view.changed = changed }
    static func dismantleNSView(_ view: Watcher, coordinator: ()) { view.stop() }

    final class Watcher: NSView {
        var changed: ((Place?) -> Void)?
        private var timer: Timer?
        private var last: Place?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.look() }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }

        func stop() {
            timer?.invalidate()
            timer = nil
        }

        private func look() {
            let place = current()
            guard place != last else { return }
            last = place
            // For a real run: what AppKit reported when the buttons came and went.
            let button = window?.standardWindowButton(.zoomButton)
            let text = "window buttons \(place.map { "right \($0.right) middle \($0.middle)" } ?? "away"), in "
                + "\(button?.window?.className ?? "none")"
            Logger(subsystem: "io.github.aedev.flow.mac", category: "fullscreen").notice("\(text, privacy: .public)")
            changed?(place)
        }

        private func current() -> Place? {
            guard let window, window.styleMask.contains(.fullScreen), let screen = window.screen,
                  let button = window.standardWindowButton(.zoomButton), let holder = button.window,
                  holder.isVisible, holder.alphaValue > 0.5, !button.isHiddenOrHasHiddenAncestor
            else { return nil }
            // Faded out counts as away.
            var view: NSView? = button
            while let current = view {
                if current.alphaValue < 0.5 { return nil }
                view = current.superview
            }
            let frame = holder.convertToScreen(button.convert(button.bounds, to: nil))
            // Slid up past the top of the screen counts as away too.
            guard frame.midY < screen.frame.maxY, frame.intersects(screen.frame) else { return nil }
            return Place(right: (frame.maxX - window.frame.minX).rounded(),
                         middle: (window.frame.maxY - frame.midY).rounded())
        }
    }
}
