import FlowCore
import SwiftUI

extension EnvironmentValues {
    /// True in the full screen window (`PlayerScreen`), where the video is all there is.
    @Entry var isPlayerScreen = false
    /// The full screen window lies over an already full screen one and has no green button.
    @Entry var needsExitButton = false
}

/// What the full screen window shows: the open video's page as its full screen self.
struct PlayerScreenView: View {
    @Environment(AppState.self) private var appState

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
        .modifier(LibraryPrompts(tab: appState, active: true))
        .environment(\.isPlayerScreen, true)
    }
}

/// The title and channel beside the window buttons, shown with the player's controls.
struct PlayerScreenTitle: View {
    @Environment(AppState.self) private var appState
    @Environment(PlayerController.self) private var controller

    var body: some View {
        FullScreenTitle(title: appState.videoTitle, channel: controller.info?.video.channelName ?? "")
            .foregroundStyle(.white)
            .opacity(appState.fullScreenControlsShown ? 1 : 0)
            .animation(.easeInOut(duration: 0.25), value: appState.fullScreenControlsShown)
            .onHover { appState.pointerOnFullScreenTitle = $0 }
            .environment(\.colorScheme, .dark)
    }
}
