import SwiftUI
import AVKit

/// Wraps AppKit's `AVPlayerView` for SwiftUI.
///
/// SwiftUI has its own `VideoPlayer`, but `AVPlayerView` gives the full macOS
/// controls: Picture in Picture, full screen, AirPlay and chapter scrubbing.
/// `NSViewRepresentable` is how SwiftUI hosts any AppKit view.
struct PlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .floating
        view.allowsPictureInPicturePlayback = true
        view.showsFullScreenToggleButton = true
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }
}
