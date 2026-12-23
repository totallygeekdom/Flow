import SwiftUI
import FlowCore

/// A "Add to Playlist" menu: your playlists with a checkmark on the ones holding `video`,
/// then "New Playlist…". Works in context menus and as a toolbar-style button.
struct AddToPlaylistMenu<Label: View>: View {
    let video: Video
    let label: Label

    @Environment(LibraryModel.self) private var library

    init(video: Video, label: Label) {
        self.video = video
        self.label = label
    }

    var body: some View {
        Menu {
            ForEach(library.data.userPlaylists) { playlist in
                Button {
                    library.togglePlaylistMembership(video, in: playlist.id)
                } label: {
                    if playlist.contains(video.id) {
                        SwiftUI.Label(playlist.name, systemImage: "checkmark")
                    } else {
                        Text(playlist.name)
                    }
                }
            }
            if !library.data.userPlaylists.isEmpty { Divider() }
            Button("New Playlist…") { library.nameRequest = PlaylistNameRequest(adding: video) }
        } label: {
            label
        }
    }
}

extension AddToPlaylistMenu where Label == Text {
    /// The plain text version, for context menus.
    init(video: Video) {
        self.init(video: video, label: Text("Add to Playlist"))
    }
}

/// A playlist you made: its videos in order, with Play, and a menu to rename or delete it.
struct UserPlaylistView: View {
    let playlistId: String

    @Environment(LibraryModel.self) private var library
    @Environment(AppState.self) private var appState
    @Environment(PlayerController.self) private var playerController
    @State private var confirmingDelete = false

    private var playlist: UserPlaylist? { library.data.userPlaylists.first { $0.id == playlistId } }

    var body: some View {
        if let playlist {
            List {
                VStack(alignment: .leading, spacing: 6) {
                    Text(playlist.name).font(.title.bold())
                    Text("\(playlist.videos.count) videos").foregroundStyle(.secondary)
                    if !playlist.videos.isEmpty {
                        HStack {
                            Button("Play All", systemImage: "play.fill") { play(playlist, from: 0) }
                                .buttonStyle(.borderedProminent)
                            Button("Shuffle", systemImage: "shuffle") {
                                play(playlist, from: Int.random(in: playlist.videos.indices), shuffle: true)
                            }
                            PlaylistDownloadButton(id: playlist.id, title: playlist.name, videos: playlist.videos)
                        }
                    }
                }
                .padding(.vertical, 8)

                if playlist.videos.isEmpty {
                    Text("Add videos from the Add to Playlist button on a video.").foregroundStyle(.secondary)
                }
                ForEach(Array(playlist.videos.enumerated()), id: \.element.id) { index, video in
                    Button { play(playlist, from: index) } label: {
                        HStack(spacing: 10) {
                            Text("\(index + 1)")
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 28, alignment: .trailing)
                            VideoRow(video: video)
                        }
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        QueueMenuItems(video: video)
                        Button("Remove from Playlist", role: .destructive) {
                            library.togglePlaylistMembership(video, in: playlist.id)
                        }
                    }
                }
            }
            .navigationTitle(playlist.name)
            .toolbar {
                Menu("Playlist", systemImage: "ellipsis.circle") {
                    Button("Rename…") { library.nameRequest = PlaylistNameRequest(renaming: playlist) }
                    Button("Delete Playlist", role: .destructive) { confirmingDelete = true }
                }
                .help("More Options")
            }
            .confirmationDialog("Delete \"\(playlist.name)\"?", isPresented: $confirmingDelete) {
                Button("Delete", role: .destructive) {
                    library.deletePlaylist(playlist.id)
                    appState.goBack()
                }
            } message: {
                Text("The videos stay on YouTube; only this list goes away.")
            }
        } else {
            ContentUnavailableView("Playlist Deleted", systemImage: "trash")
        }
    }

    private func play(_ playlist: UserPlaylist, from index: Int, shuffle: Bool = false) {
        let start = playerController.queue.set(playlist.videos, startIndex: index, title: playlist.name, shuffle: shuffle)
        if let start { appState.path.append(start) }
    }
}
