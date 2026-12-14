import SwiftUI
import FlowCore

/// A playlist's page: its title and owner, then its videos in order.
struct PlaylistView: View {
    let playlist: Playlist

    @State private var loaded: Playlist?
    @State private var videos: [Video] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var shown: Playlist { loaded ?? playlist }

    var body: some View {
        List {
            VStack(alignment: .leading, spacing: 4) {
                Text(shown.title).font(.title.bold())
                let details = [shown.channelName, videos.isEmpty ? nil : "\(videos.count) videos"]
                    .compactMap { $0 }.filter { !$0.isEmpty }
                Text(details.joined(separator: " · ")).foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)

            if isLoading {
                ProgressView().frame(maxWidth: .infinity).padding()
            } else if let errorMessage {
                ContentUnavailableView("Couldn't Load Playlist", systemImage: "wifi.exclamationmark", description: Text(errorMessage))
            } else {
                ForEach(Array(videos.enumerated()), id: \.element.id) { index, video in
                    NavigationLink(value: video) {
                        HStack(spacing: 10) {
                            Text("\(index + 1)")
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 28, alignment: .trailing)
                            VideoRow(video: video)
                        }
                    }
                }
            }
        }
        .navigationTitle(shown.title)
        .task(id: playlist.id) {
            do {
                let page = try await InnerTube.shared.playlist(id: playlist.id)
                loaded = page.playlist
                videos = page.videos
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }
}
