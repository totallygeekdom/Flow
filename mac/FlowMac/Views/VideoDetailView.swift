import SwiftUI
import FlowCore

/// The video page: player on top, then title, channel and description.
struct VideoDetailView: View {
    let video: Video
    @Environment(PlayerController.self) private var playerController

    /// Prefer the full details from the player response once they've loaded.
    private var shown: Video {
        playerController.info?.video.id == video.id ? playerController.info!.video : video
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                PlayerView(player: playerController.player)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .background(.black)
                    .overlay {
                        if playerController.isLoading {
                            ProgressView().controlSize(.large)
                        } else if let message = playerController.errorMessage {
                            ContentUnavailableView("Can't Play This Video", systemImage: "exclamationmark.triangle", description: Text(message))
                                .foregroundStyle(.white)
                        }
                    }

                Text(shown.title)
                    .font(.title2.bold())
                    .textSelection(.enabled)

                HStack {
                    Text(shown.channelName).font(.headline)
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
            .padding()
        }
        .navigationTitle(shown.title)
        // `.task(id:)` runs when the view appears and again if the id changes.
        .task(id: video.id) {
            await playerController.play(video)
        }
    }
}
