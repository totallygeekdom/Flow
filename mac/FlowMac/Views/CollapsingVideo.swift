import AppKit
import os
import SwiftUI

/// The video on its way between its page and the mini player.
///
/// It is a second picture of the same player laid over the pages, so nothing is rebuilt: the
/// page's own video stays where it is, and playback never stops.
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
                // Until it can be seen it stays over the page's video, then catches up.
                let ready = appState.isCopyReady || appState.isExpanding
                let t = ready ? appState.collapseProgress : 0
                ZStack {
                    ZStack {
                        if let still = appState.collapseStill {
                            Color.black
                            Image(decorative: still, scale: 1).resizable().scaledToFit()
                        }
                        PlayerSurface(playerController: controller, ownsPictureInPicture: false,
                                      clearBackground: appState.collapseStill != nil || !appState.isCopyReady,
                                      onReady: { appState.copyBecameReady() })
                    }
                        .frame(width: from.width + (to.width - from.width) * t,
                               height: from.height + (to.height - from.height) * t)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .shadow(color: .black.opacity(0.25 * t), radius: 12, y: 4)
                        .position(x: from.midX + (to.midX - from.midX) * t,
                                  y: from.midY + (to.midY - from.midY) * t)
                        .opacity(appState.copyOpacity)
                }
                .animation(.easeOut(duration: 0.12), value: ready)
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { appState.floatingSize = $0 }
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
        // With several video pages in the stack, only the one on screen is in the window.
        let onScreen: () -> PlayerLayerView? = { [weak space, weak controller] in
            controller?.pageSurfaces.allObjects.first {
                $0.window != nil && $0.window === space?.window && !$0.bounds.isEmpty
            }
        }
        appState.setPageVideoHidden = { [weak controller] hidden in
            if hidden {
                onScreen()?.playerLayer.opacity = 0
            } else {
                controller?.pageSurfaces.allObjects.forEach { $0.playerLayer.opacity = 1 }
            }
        }
        appState.frameOnScreen = { [weak space, weak controller] in
            controller?.surfaces.allObjects.lazy
                .filter { $0.window != nil && $0.window === space?.window && !$0.bounds.isEmpty }
                .compactMap { $0.playerLayer.displayedFrame() }
                .first
        }
        appState.videoToCollapse = { [weak space, weak controller] quietly in
            // Only a video that will be in the mini player afterwards: loaded, with its
            // picture on, and not already in Picture in Picture.
            guard let space, let controller else { return nil }
            let log = Logger(subsystem: "io.github.aedev.flow.mac", category: "backswipe")
            let video = onScreen()
            let loaded = controller.info != nil && controller.requestedID == controller.info?.video.id
            let inPip = controller.pictureInPicture?.isPictureInPictureActive == true
            guard loaded, !controller.isSoundOnly, !inPip, let video else {
                if !quietly { log.notice("no shrink: loaded \(loaded), sound only \(controller.isSoundOnly), in PiP \(inPip), picture on screen \(video != nil), pictures known \(controller.pageSurfaces.count)") }
                return nil
            }
            let frame = space.convert(video.bounds, from: video)
            if !quietly { log.notice("shrinking from \(NSStringFromRect(frame), privacy: .public)") }
            return frame
        }
        return space
    }

    func updateNSView(_ space: Space, context: Context) {}
}
