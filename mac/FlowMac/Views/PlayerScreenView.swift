import FlowCore
import SwiftUI

extension EnvironmentValues {
    /// True in the full screen window (`PlayerScreen`), where the video is all there is.
    @Entry var isPlayerScreen = false
}

/// What the full screen window shows: the open video's page as its full screen self, with the
/// exit button and title in the window's toolbar.
struct PlayerScreenView: View {
    @Environment(AppState.self) private var appState
    @Environment(PlayerController.self) private var controller

    var body: some View {
        ZStack {
            Color.black
            if let video = appState.openedVideo {
                VideoDetailView(video: video)
                    .id(appState.videoKey)
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .bottom) { ActionToastView() }
        .toolbar {
            ToolbarItem(placement: .navigation) {
                IconButton("Exit Full Screen", systemImage: "arrow.down.right.and.arrow.up.left", shortcut: "Esc") {
                    appState.setVideoFullscreen(false)
                }
                .onHover { appState.pointerOnFullScreenTitle = $0 }
            }
            ToolbarItem(placement: .navigation) {
                FullScreenTitle(title: appState.videoTitle,
                                channel: controller.info?.video.channelName ?? "",
                                hovered: { appState.pointerOnFullScreenTitle = $0 })
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .environment(\.isPlayerScreen, true)
    }
}
