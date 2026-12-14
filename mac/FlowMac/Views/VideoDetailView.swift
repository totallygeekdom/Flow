import SwiftUI
import FlowCore

/// The video page: player on top, then title, channel and description.
/// In theater mode only the player is shown, filling the window.
struct VideoDetailView: View {
    let video: Video
    @Environment(PlayerController.self) private var playerController
    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @State private var related: [Video] = []

    /// Prefer the full details from the player response once they've loaded.
    private var shown: Video {
        playerController.info?.video.id == video.id ? playerController.info!.video : video
    }

    var body: some View {
        Group {
            if appState.isTheaterMode {
                player
            } else {
                // Wide windows put "Up next" beside the video, like YouTube on desktop;
                // narrow ones put it underneath, like Flow on Android.
                GeometryReader { geometry in
                    let wide = geometry.size.width > 1100
                    ScrollView {
                        HStack(alignment: .top, spacing: 20) {
                            VStack(alignment: .leading, spacing: 12) {
                                player
                                    .aspectRatio(16 / 9, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                details
                                if !wide { upNext }
                            }
                            if wide {
                                upNext.frame(width: 380)
                            }
                        }
                        .padding()
                    }
                }
            }
        }
        .navigationTitle(shown.title)
        // `.task(id:)` runs when the view appears and again if the id changes.
        .task(id: video.id) {
            await playerController.play(video)
        }
        .task(id: video.id) {
            related = (try? await InnerTube.shared.related(videoId: video.id)) ?? []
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
            Spacer()
            actions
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

    /// Like, Watch Later and Share. Likes stay on this Mac and teach FlowNeuro.
    private var actions: some View {
        HStack(spacing: 8) {
            Button {
                library.toggleLike(shown, description: playerController.info?.description)
            } label: {
                Label("Like", systemImage: library.isLiked(shown) ? "hand.thumbsup.fill" : "hand.thumbsup")
            }
            .help(library.isLiked(shown) ? "Remove from Liked Videos" : "Add to Liked Videos")

            Button {
                library.toggleWatchLater(shown)
            } label: {
                Label("Watch Later", systemImage: library.isInWatchLater(shown) ? "clock.fill" : "clock")
            }
            .help(library.isInWatchLater(shown) ? "Remove from Watch Later" : "Save to Watch Later")

            ShareLink(item: URL(string: "https://youtu.be/\(video.id)")!) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
        }
        .labelStyle(.iconOnly)
        .controlSize(.large)
    }

    @ViewBuilder
    private var upNext: some View {
        if !related.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Up next").font(.title3.bold())
                ForEach(related) { video in
                    NavigationLink(value: video) { VideoRow(video: video) }
                        .buttonStyle(.plain)
                }
            }
        }
    }
}
