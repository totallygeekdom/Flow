import SwiftUI
import FlowCore

/// A playlist's page: its title and owner, then its videos in order.
struct PlaylistView: View {
    let playlist: Playlist

    @State private var loaded: Playlist?
    @State private var videos: [Video] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var continuation: String?
    /// Set when the next page failed; the end of the list then offers to try again.
    @State private var nextPageFailed = false
    @Environment(LibraryModel.self) private var library

    private var shown: Playlist { loaded ?? playlist }

    var body: some View {
        // A ScrollView with a lazy stack, like the channel page, rather than a List: the
        // load-more row's task didn't fire dependably as the last row of a Mac List.
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text(shown.title).font(.title.bold())
                let details = [shown.channelName, videos.isEmpty ? nil : "\(max(shown.videoCount ?? 0, videos.count)) videos"]
                    .compactMap { $0 }.filter { !$0.isEmpty }
                Text(details.joined(separator: " · ")).foregroundStyle(.secondary)
                HStack {
                    if let first = videos.first {
                        NavigationLink(value: first) { Label("Play", systemImage: "play.fill") }
                            .buttonStyle(.borderedProminent)
                    }
                    Button {
                        library.toggleSaved(shown)
                    } label: {
                        Label(library.isSaved(shown) ? "Saved" : "Save to Library",
                              systemImage: library.isSaved(shown) ? "checkmark" : "plus")
                    }
                }
                .padding(.top, 6)
            }
            .padding(.vertical, 8)
            .padding(.horizontal)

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
                        .padding(.vertical, 4)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal)
                }
                if let token = continuation {
                    if nextPageFailed {
                        Button("Couldn't load more. Try Again") {
                            nextPageFailed = false
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                    } else {
                        // `.id` gives each page's spinner a fresh task, as in search and channels.
                        LoadMoreRow { await loadMore(token) }.id(token)
                    }
                }
            }
          }
          .padding(.vertical)
        }
        .navigationTitle(shown.title)
        .task(id: playlist.id) {
            do {
                let page = try await SharedEngine.playlist(id: playlist.id)
                var details = page.playlist
                details.thumbnailURL = details.thumbnailURL ?? playlist.thumbnailURL
                loaded = details
                videos = page.videos
                continuation = page.continuation
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }

    private func loadMore(_ token: String) async {
        let page: PlaylistPage
        do {
            page = try await SharedEngine.playlist(id: playlist.id, continuation: token)
        } catch is CancellationError {
            return // Scrolled away; the row asks again when it reappears.
        } catch {
            print("Playlist \(playlist.id): next page failed: \(error)")
            nextPageFailed = true // Keep the token so Try Again can ask for the same page.
            return
        }
        let known = Set(videos.map(\.id))
        videos += page.videos.filter { !known.contains($0.id) }
        continuation = page.continuation
    }
}

/// Shown at the end of a list that has more pages. When it scrolls into
/// view it loads the next page, so lists grow as you scroll.
struct LoadMoreRow: View {
    let load: () async -> Void

    var body: some View {
        ProgressView()
            .controlSize(.small)
            .frame(maxWidth: .infinity)
            .padding()
            .task { await load() }
    }
}
