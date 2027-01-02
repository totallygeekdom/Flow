import SwiftUI
import AVKit

/// Draws the video with a bare `AVPlayerLayer`, so we can put our own controls
/// on top instead of AVKit's built-in ones.
///
/// Picture in Picture needs an `AVPictureInPictureController` tied to that
/// layer. We hand it back to `PlayerController` so the PiP button can use it.
struct PlayerSurface: NSViewRepresentable {
    let playerController: PlayerController
    /// Only the main video page owns Picture in Picture; the mini player doesn't.
    var ownsPictureInPicture = true
    /// A Short without Picture in Picture still has to know when its window goes out of sight.
    var watchesWindow = false
    /// Lets whatever is behind show where the video leaves black bars.
    var clearBackground = false
    var gravity: AVLayerVideoGravity = .resizeAspect
    /// Told once the first frame can be seen.
    var onReady: (() -> Void)?

    func makeNSView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.playerLayer.player = playerController.player
        view.playerLayer.videoGravity = gravity
        if onReady == nil { playerController.surfaces.add(view) }
        if let onReady {
            view.readiness = view.playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { layer, _ in
                guard layer.isReadyForDisplay else { return }
                Task { @MainActor in onReady() }
            }
        }
        if ownsPictureInPicture {
            view.onShown = { [weak playerController, weak view] in
                if let view { playerController?.pageSurfaces.add(view) }
            }
            playerController.pictureInPicture = AVPictureInPictureController(playerLayer: view.playerLayer)
        }
        if ownsPictureInPicture || watchesWindow {
            view.onVisibilityChange = { [weak playerController] visible in
                playerController?.playerWindowChanged(visible: visible)
            }
        }
        return view
    }

    func updateNSView(_ view: PlayerLayerView, context: Context) {
        view.playerLayer.videoGravity = gravity
        view.layer?.backgroundColor = clearBackground ? NSColor.clear.cgColor : NSColor.black.cgColor
    }
}

final class PlayerLayerView: NSView {
    let playerLayer = AVPlayerLayer()
    /// Told when the window holding the video goes out of sight or comes back: minimized,
    /// hidden, fully covered, or left behind on another Space.
    var onVisibilityChange: ((Bool) -> Void)?
    /// Told each time the view reaches a window, including on coming back to its page.
    var onShown: (() -> Void)?
    private var occlusionObserver: NSObjectProtocol?
    var readiness: NSKeyValueObservation?
    private var settling: Task<Void, Never>?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { onShown?() }
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        occlusionObserver = nil
        settling?.cancel()
        guard onVisibilityChange != nil, let window else { return }
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.visibilityMayHaveChanged() }
        }
    }

    /// Waits a moment first, so a window that's only animating (into full screen, say) doesn't count.
    private func visibilityMayHaveChanged() {
        settling?.cancel()
        settling = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self, let window = self.window else { return }
            // macOS also calls a window unseen while it animates into full screen or to a new
            // size. That isn't leaving: Android only floats the video when you leave the app.
            let left = window.isMiniaturized || NSApp.isHidden || !NSApp.isActive
            self.onVisibilityChange?(window.occlusionState.contains(.visible) || !left)
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }
}

/// Lets a row's text open the AirPlay list too. macOS has no call for that, only its own button,
/// so this presses the button inside it; the button itself works either way.
final class AirPlayOpener {
    weak var picker: AVRoutePickerView?

    @MainActor func open() {
        picker.flatMap(Self.button)?.performClick(nil)
    }

    @MainActor private static func button(in view: NSView) -> NSButton? {
        for child in view.subviews {
            if let found = child as? NSButton ?? button(in: child) { return found }
        }
        return nil
    }
}

/// AppKit's AirPlay button, which shows the list of nearby AirPlay devices.
struct AirPlayButton: NSViewRepresentable {
    let player: AVPlayer
    /// Called as the device list opens, to say what AirPlay can't send.
    var opened: () -> Void = {}
    var opener: AirPlayOpener?
    /// In full screen. The device list is macOS's own, so the picker is told as well as the window.
    var dark = false

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, AVRoutePickerViewDelegate {
        var opened: () -> Void = {}

        func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) {
            opened()
        }
    }

    func makeNSView(context: Context) -> RoutePickerHost {
        let host = RoutePickerHost()
        let picker = host.picker
        context.coordinator.opened = opened
        picker.delegate = context.coordinator
        picker.player = player
        picker.isRoutePickerButtonBordered = false
        picker.setRoutePickerButtonColor(.labelColor, for: .normal)
        opener?.picker = host.picker
        return host
    }

    func updateNSView(_ host: RoutePickerHost, context: Context) {
        host.picker.appearance = dark ? NSAppearance(named: .darkAqua) : nil
        opener?.picker = host.picker
        context.coordinator.opened = opened
    }
}

/// macOS's AirPlay button at its usual size, taking clicks over all of the view around it.
final class RoutePickerHost: NSView {
    let picker = AVRoutePickerView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(picker)
    }

    required init?(coder: NSCoder) { fatalError("Not made from a nib") }

    override func layout() {
        super.layout()
        picker.frame = NSRect(x: (bounds.width - 18) / 2, y: (bounds.height - 18) / 2, width: 18, height: 18)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Should the picker stop holding an ordinary button, it takes its own clicks as before.
        guard let hit = super.hitTest(point) else { return nil }
        return button(in: picker) == nil ? hit : self
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        button(in: picker)?.performClick(nil)
    }

    private func button(in view: NSView) -> NSButton? {
        for child in view.subviews {
            if let button = child as? NSButton ?? button(in: child) { return button }
        }
        return nil
    }
}
