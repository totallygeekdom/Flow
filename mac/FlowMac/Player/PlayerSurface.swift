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

    func makeNSView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.playerLayer.player = playerController.player
        view.playerLayer.videoGravity = .resizeAspect
        if ownsPictureInPicture {
            playerController.pictureInPicture = AVPictureInPictureController(playerLayer: view.playerLayer)
        }
        return view
    }

    func updateNSView(_ view: PlayerLayerView, context: Context) {}
}

final class PlayerLayerView: NSView {
    let playerLayer = AVPlayerLayer()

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

/// AppKit's AirPlay button, which shows the list of nearby AirPlay devices.
struct AirPlayButton: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.player = player
        picker.isRoutePickerButtonBordered = false
        picker.setRoutePickerButtonColor(.white, for: .normal)
        return picker
    }

    func updateNSView(_ picker: AVRoutePickerView, context: Context) {}
}
