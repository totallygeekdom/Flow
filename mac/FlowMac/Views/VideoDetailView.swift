import SwiftUI
import FlowCore

/// The video page: player on top, then title, channel and description.
/// In theater mode only the player is shown, filling the window.
struct VideoDetailView: View {
    let video: Video
    @Environment(PlayerController.self) private var playerController
    @Environment(AppState.self) private var appState

    /// Prefer the full details from the player response once they've loaded.
    private var shown: Video {
        playerController.info?.video.id == video.id ? playerController.info!.video : video
    }

    var body: some View {
        Group {
            if appState.isTheaterMode {
                player
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        player
                            .aspectRatio(16 / 9, contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        details
                    }
                    .padding()
                }
            }
        }
        .navigationTitle(shown.title)
        // `.task(id:)` runs when the view appears and again if the id changes.
        .task(id: video.id) {
            await playerController.play(video)
        }
        .onAppear { playerController.isOnVideoPage = true }
        .onDisappear {
            appState.isTheaterMode = false
            // Keeps playing in the mini player.
            playerController.isOnVideoPage = false
        }
    }

    private var player: some View {
        ZStack {
            PlayerSurface(playerController: playerController)
            PlayerOverlay(title: shown.title)
            if playerController.isLoading {
                ProgressView().controlSize(.large)
            } else if let message = playerController.errorMessage {
                ContentUnavailableView("Can't Play This Video", systemImage: "exclamationmark.triangle", description: Text(message))
                    .foregroundStyle(.white)
            }
        }
        .background(.black)
    }

    @ViewBuilder
    private var details: some View {
        Text(shown.title)
            .font(.title2.bold())
            .textSelection(.enabled)

        HStack {
            if let channelId = shown.channelId {
                NavigationLink(value: Channel(id: channelId, name: shown.channelName)) {
                    Text(shown.channelName).font(.headline)
                }
                .buttonStyle(.plain)
                SubscribeButton(channel: Channel(id: channelId, name: shown.channelName))
                    .controlSize(.small)
            } else {
                Text(shown.channelName).font(.headline)
            }
            if let views = shown.viewCount {
                Text("· \(views.formatted()) views").foregroundStyle(.secondary)
            }
        }

        if playerController.info?.video.id == video.id,
           let description = playerController.info?.description, !description.isEmpty {
            Text(description)
                .textSelection(.enabled)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}
