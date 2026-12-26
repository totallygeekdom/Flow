import AppKit
import AVFoundation
import os

/// The video's way into full screen and back: the picture alone grows from its place on the page
/// until it fills the screen, and shrinks back to the same place.
///
/// macOS's own full screen animation moves the whole window, and SwiftUI draws none of the changes
/// made during it until it ends. So a second picture of the same player flies on a panel above
/// everything, and the window changes unseen underneath.
@MainActor
final class VideoZoom {
    /// `log show --predicate 'category == "fullscreen"' --last 1h` after a failure.
    private static let log = Logger(subsystem: "io.github.aedev.flow.mac", category: "fullscreen")
    private static let duration: TimeInterval = 0.4

    private var panel: NSPanel?
    private var picture: AVPlayerLayer?
    private var shade: CALayer?
    private var task: Task<Void, Never>?

    nonisolated init() {}

    var isRunning: Bool { panel != nil }

    /// Runs `change`, the switch itself, behind the flying picture. Without a picture to fly
    /// (none on screen yet, or Reduce Motion) it only runs `change`.
    ///
    /// `windowMoves` is the notification that ends the window's own full screen animation, when
    /// the switch starts one.
    func run(entering: Bool, in window: NSWindow?, windowMoves: Notification.Name?, change: @escaping () -> Void) {
        cancel()
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, NSApp.isActive,
              let window, let screen = window.screen,
              let surface = Self.surface(in: window), let player = surface.playerLayer.player
        else { return change() }
        let from = Self.screenRect(of: surface)
        guard !from.isEmpty else { return change() }

        let layer = makePanel(on: screen, player: player, gravity: Self.gravity(of: surface))
        let start = from.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        Self.apply(0) {
            layer.frame = start
            layer.cornerRadius = entering ? Design.thumbnailRadius : 0
            shade?.opacity = entering ? 0 : 1
        }
        panel?.alphaValue = 0
        panel?.orderFrontRegardless()

        task = Task { @MainActor [weak self] in
            // Invisible until it has a frame to show, or it would flash black.
            let ready = await Self.wait(seconds: 0.4) { layer.isReadyForDisplay }
            guard let self, !Task.isCancelled else { return }
            guard ready else {
                Self.log.notice("zoom: no frame in time")
                self.remove()
                return change()
            }
            self.panel?.alphaValue = 1

            let arrived = Arrival(windowMoves == nil)
            let observer = windowMoves.map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { _ in
                    MainActor.assumeIsolated { arrived.done = true }
                }
            }
            defer { observer.map(NotificationCenter.default.removeObserver) }

            if entering {
                // A screen with a notch keeps the top strip out of full screen.
                let area = CGRect(x: 0, y: 0, width: screen.frame.width,
                                  height: screen.frame.height - screen.safeAreaInsets.top)
                let size = player.currentItem?.presentationSize ?? .zero
                let full = size.width > 0 && size.height > 0
                    ? AVMakeRect(aspectRatio: size, insideRect: area) : area
                await self.move(layer, to: full, corner: 0, shade: 1)
                guard !Task.isCancelled else { return }
                change()
                _ = await Self.wait(seconds: 2) { arrived.done }
                // The page is rebuilt for full screen, with a new picture to wait for.
                try? await Task.sleep(for: .milliseconds(150))
                _ = await Self.wait(seconds: 1) { Self.surface(in: window)?.playerLayer.isReadyForDisplay == true }
                guard !Task.isCancelled else { return }
                await self.fadeOut()
            } else {
                change()
                _ = await Self.wait(seconds: 2) { arrived.done }
                try? await Task.sleep(for: .milliseconds(150))
                _ = await Self.wait(seconds: 1) { Self.surface(in: window)?.playerLayer.isReadyForDisplay == true }
                guard !Task.isCancelled else { return }
                if let page = Self.surface(in: window), let screen = window.screen {
                    let to = Self.screenRect(of: page)
                        .offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
                    await self.move(layer, to: to, corner: Design.thumbnailRadius, shade: 0)
                } else {
                    await self.fadeOut()
                }
            }
            guard !Task.isCancelled else { return }
            self.remove()
        }
    }

    @MainActor
    private final class Arrival {
        var done: Bool
        init(_ done: Bool) { self.done = done }
    }

    /// Takes the picture away where it is. The switch, if not yet made, is not made.
    func cancel() {
        task?.cancel()
        task = nil
        remove()
    }

    private func remove() {
        picture?.player = nil
        panel?.orderOut(nil)
        panel = nil
        picture = nil
        shade = nil
    }

    private func makePanel(on screen: NSScreen, player: AVPlayer, gravity: AVLayerVideoGravity) -> AVPlayerLayer {
        let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        // Over the menu bar, and on whichever Space the window goes to.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        let shade = CALayer()
        shade.backgroundColor = NSColor.black.cgColor
        shade.frame = view.bounds
        let picture = AVPlayerLayer(player: player)
        picture.videoGravity = gravity
        picture.masksToBounds = true
        view.layer?.addSublayer(shade)
        view.layer?.addSublayer(picture)
        panel.contentView = view

        self.panel = panel
        self.picture = picture
        self.shade = shade
        return picture
    }

    private func move(_ layer: AVPlayerLayer, to frame: CGRect, corner: CGFloat, shade opacity: Float) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            Self.apply(Self.duration, then: { done.resume() }) {
                layer.frame = frame
                layer.cornerRadius = corner
                shade?.opacity = opacity
            }
        }
    }

    private func fadeOut() async {
        guard let panel else { return }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                panel.animator().alphaValue = 0
            } completionHandler: {
                done.resume()
            }
        }
    }

    private static func apply(_ duration: TimeInterval, then: (() -> Void)? = nil, _ changes: () -> Void) {
        CATransaction.begin()
        if duration > 0 {
            CATransaction.setAnimationDuration(duration)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        } else {
            CATransaction.setDisableActions(true)
        }
        if let then { CATransaction.setCompletionBlock(then) }
        changes()
        CATransaction.commit()
    }

    /// Looks again every few hundredths of a second, giving up after `seconds`.
    private static func wait(seconds: TimeInterval, until done: () -> Bool) async -> Bool {
        let deadline = Date(timeIntervalSinceNow: seconds)
        while !done() {
            if Task.isCancelled || Date() > deadline { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    /// The video page's picture: the biggest one the window is showing.
    private static func surface(in window: NSWindow) -> PlayerLayerView? {
        func all(in view: NSView) -> [PlayerLayerView] {
            if view.isHidden { return [] }
            if let surface = view as? PlayerLayerView { return [surface] }
            return view.subviews.flatMap(all)
        }
        func area(_ view: NSView) -> CGFloat { view.visibleRect.width * view.visibleRect.height }
        guard let content = window.contentView else { return nil }
        return all(in: content)
            .filter { $0.playerLayer.player != nil && area($0) > 0 }
            .max { area($0) < area($1) }
    }

    /// Where the picture itself is on the screen, black bars left out.
    private static func screenRect(of surface: PlayerLayerView) -> CGRect {
        let layer = surface.playerLayer
        let rect = layer.videoGravity == .resizeAspect ? layer.videoRect : surface.bounds
        guard let window = surface.window, !rect.isEmpty else { return .zero }
        return window.convertToScreen(surface.convert(rect, to: nil))
    }

    /// A picture cut to its own shape fills its frame exactly; the others keep their mode.
    private static func gravity(of surface: PlayerLayerView) -> AVLayerVideoGravity {
        let gravity = surface.playerLayer.videoGravity
        return gravity == .resizeAspect ? .resizeAspectFill : gravity
    }
}
