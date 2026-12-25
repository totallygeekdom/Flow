import AppKit
import AVKit

/// The floating window's button back to Flow. Without this the system only puts the picture back
/// where it came from, which may be a hidden or minimized window, or a page you've since left.
final class PictureInPictureReturn: NSObject, AVPictureInPictureControllerDelegate {
    weak var player: PlayerController?
    /// Held until the floating window has gone: showing the video's page again makes a new
    /// controller, and letting go of this one mid-way would drop the window on the spot.
    private var returning: AVPictureInPictureController?

    nonisolated func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        MainActor.assumeIsolated {
            returning = controller
            player?.returnFromPictureInPicture()
            // The system shrinks the floating window onto the video, so let it get on screen first.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { completionHandler(true) }
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        MainActor.assumeIsolated { returning = nil }
    }
}
