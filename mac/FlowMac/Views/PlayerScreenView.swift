import FlowCore
import SwiftUI

extension EnvironmentValues {
    /// True in the full screen window (`PlayerScreen`), where the video is all there is.
    @Entry var isPlayerScreen = false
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
        .environment(\.isPlayerScreen, true)
    }
}
