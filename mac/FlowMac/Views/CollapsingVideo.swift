import AppKit
import os
import SwiftUI

/// The video on its way from its page to the mini player, following a back swipe.
///
/// It is a second picture of the same player laid over the pages, so nothing is rebuilt: the
/// page's own video stays put (and fades with its page), and playback never stops.
struct CollapsingVideo: View {
    @Environment(AppState.self) private var appState
    @Environment(PlayerController.self) private var controller
    @AppStorage("miniPlayerCorner") private var corner = "bottomTrailing"
    @AppStorage("miniPlayerScale") private var scale = 0.45

    var body: some View {
        GeometryReader { container in
            if let from = appState.collapseFrom {
                let to = MiniPlayer.restingFrame(in: container.size, corner: corner, scale: scale,
                                                 wide: appState.isMiniPlayerWide)
                let t = appState.collapseProgress
                // Clear until its first frame is ready, so the page's video shows through.
                PlayerSurface(playerController: controller, ownsPictureInPicture: false, clearBackground: true)
                    .frame(width: from.width + (to.width - from.width) * t,
                           height: from.height + (to.height - from.height) * t)
                    .clipShape(RoundedRectangle(cornerRadius: 12 * t))
                    .position(x: from.midX + (to.midX - from.midX) * t,
                              y: from.midY + (to.midY - from.midY) * t)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Lies under `CollapsingVideo`, the same size as `CollapsingVideo`, and tells `AppState` where the
/// page's video is in that space.
struct CollapseAnchor: NSViewRepresentable {
    @Environment(AppState.self) private var appState
    @Environment(PlayerController.self) private var controller

    final class Space: NSView {
        // Counts from the top, as SwiftUI does.
        override var isFlipped: Bool { true }
        // It lies over the pages, so clicks must go through it.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> Space {
        let space = Space()
        appState.videoToCollapse = { [weak space, weak controller] in
            // Only a video that will be in the mini player afterwards: loaded, with its
            // picture on, and not already in Picture in Picture.
            guard let space, let controller else { return nil }
            let log = Logger(subsystem: "io.github.aedev.flow.mac", category: "backswipe")
            // With several video pages in the stack, only the one on screen is in the window.
            let video = controller.pageSurfaces.allObjects.first {
                $0.window != nil && $0.window === space.window && !$0.bounds.isEmpty
            }
            let loaded = controller.info != nil && controller.requestedID == controller.info?.video.id
            let inPip = controller.pictureInPicture?.isPictureInPictureActive == true
            guard loaded, !controller.isSoundOnly, !inPip, let video else {
                log.notice("no shrink: loaded \(loaded), sound only \(controller.isSoundOnly), in PiP \(inPip), picture on screen \(video != nil), pictures known \(controller.pageSurfaces.count)")
                return nil
            }
            let frame = space.convert(video.bounds, from: video)
            log.notice("shrinking from \(NSStringFromRect(frame), privacy: .public)")
            return frame
        }
        return space
    }

    func updateNSView(_ space: Space, context: Context) {}
}
