import SwiftUI
import FlowCore
import FlowShared
import UniformTypeIdentifiers

/// Android's playlist sort orders, in its menu's order. The raw value is what it stores.
enum PlaylistOrder: String, CaseIterable, Identifiable {
    case manual, dateAddedNewest = "date_added_newest", dateAddedOldest = "date_added_oldest",
         mostPopular = "most_popular", publishedNewest = "date_published_newest",
         publishedOldest = "date_published_oldest", longest, shortest

    var id: String { rawValue }

    var title: String {
        switch self {
        case .manual: "Manual"
        case .dateAddedNewest: "Date added (newest)"
        case .dateAddedOldest: "Date added (oldest)"
        case .mostPopular: "Most popular"
        case .publishedNewest: "Date published (newest)"
        case .publishedOldest: "Date published (oldest)"
        case .longest: "Longest"
        case .shortest: "Shortest"
        }
    }

    /// A YouTube playlist carries no date a video was added.
    static func available(isLocal: Bool) -> [PlaylistOrder] {
        isLocal ? allCases : allCases.filter { $0 != .dateAddedNewest && $0 != .dateAddedOldest }
    }

    static func stored(for playlistId: String) -> PlaylistOrder {
        UserDefaults.standard.string(forKey: "playlistSort.\(playlistId)").flatMap(PlaylistOrder.init) ?? .manual
    }

    func store(for playlistId: String) {
        UserDefaults.standard.set(rawValue, forKey: "playlistSort.\(playlistId)")
    }

    /// Sorted by Android's own code.
    func sorted(_ videos: [Video]) -> [Video] {
        guard self != .manual else { return videos }
        let ids = FlowPlaylist.shared.sortedIds(videos: videos.map(sharedPlaylistVideo), order: rawValue)
        let byId = Dictionary(videos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byId[$0] }
    }
}

private func sharedPlaylistVideo(_ video: Video) -> SharedPlaylistVideo {
    SharedPlaylistVideo(
        id: video.id,
        title: video.title,
        channelName: video.channelName,
        channelId: video.channelId ?? "",
        thumbnailUrl: video.thumbnailURL?.absoluteString ?? "",
        channelThumbnailUrl: video.channelThumbnailURL?.absoluteString ?? "",
        durationSeconds: Int32(video.duration ?? 0),
        viewCount: Int64(video.viewCount ?? 0),
        uploadDate: video.publishedText ?? ""
    )
}

/// The playlist file Android exports, which Flow on a phone can import.
struct PlaylistExport: Transferable {
    let name: String
    let videos: [Video]

    var fileName: String { FlowPlaylist.shared.fileName(playlistName: name) }

    var text: String {
        FlowPlaylist.shared.fileText(name: name, videos: videos.map(sharedPlaylistVideo),
                                     nowMillis: Int64(Date().timeIntervalSince1970 * 1000))
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { export in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(export.fileName)
            try export.text.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
    }

    /// Asks where to save, then writes the file.
    @MainActor
    func save() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = fileName
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

/// Android's tablet playlist page: the cover, title and buttons in a 360-wide pane beside the
/// videos. A narrow window puts them on top of the list.
struct PlaylistPanes<Header: View, Rows: View>: View {
    @ViewBuilder let header: Header
    /// Given the header when it belongs at the top of the list.
    @ViewBuilder let rows: (_ showsHeader: Bool) -> Rows

    var body: some View {
        GeometryReader { space in
            if space.size.width >= 840 {
                HStack(spacing: 0) {
                    ScrollView { header.padding(24) }
                        .frame(width: 360)
                    Divider()
                    rows(false)
                }
            } else {
                rows(true)
            }
        }
    }
}

/// The cover, title, details and buttons of a playlist.
struct PlaylistHeader<Actions: View>: View {
    let title: String
    let details: String
    let coverURL: URL?
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    AsyncImage(url: coverURL) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: {
                        Rectangle().fill(.quaternary)
                            .overlay { Image(systemName: "list.and.film").font(.largeTitle).foregroundStyle(.secondary) }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: 360)
            Text(title).font(.title.bold())
            if !details.isEmpty { Text(details).foregroundStyle(.secondary) }
            actions
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Add all to playlist".
struct AddAllMenu: View {
    let videos: [Video]
    @Environment(LibraryModel.self) private var library

    var body: some View {
        Menu {
            ForEach(library.data.userPlaylists) { playlist in
                Button(playlist.name) { library.addToPlaylist(videos, to: playlist.id) }
            }
            if !library.data.userPlaylists.isEmpty { Divider() }
            Button("New Playlist…") { library.nameRequest = PlaylistNameRequest(addingAll: videos) }
        } label: {
            Image(systemName: "text.badge.plus")
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .tooltip("Add all to playlist")
        .clickable()
    }
}

/// Downloads every video of a playlist that isn't downloaded yet, after asking.
struct DownloadAllButton: View {
    /// Loads any pages still missing, then gives the videos.
    let videos: () async -> [Video]

    @Environment(DownloadManager.self) private var downloads
    @State private var pending: [Video] = []
    @State private var isAsking = false
    @State private var isLoading = false
    @State private var nothingLeft = false

    var body: some View {
        Button {
            isLoading = true
            Task {
                pending = await videos().filter { !downloads.isDownloaded($0.id) }
                isLoading = false
                if pending.isEmpty { nothingLeft = true } else { isAsking = true }
            }
        } label: {
            if isLoading {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: "arrow.down.circle")
            }
        }
        .disabled(isLoading)
        .tooltip("Download all")
        .clickable()
        .confirmationDialog("Download \(pending.count) videos?", isPresented: $isAsking) {
            Button("Download") { for video in pending { downloads.start(video) } }
        }
        .alert("Every video is already downloaded.", isPresented: $nothingLeft) {}
    }
}

/// Search within the playlist and its sort order.
struct PlaylistListControls: View {
    @Binding var query: String
    @Binding var order: PlaylistOrder
    let isLocal: Bool

    var body: some View {
        HStack {
            TextField("Search in playlist", text: $query)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 320)
                .onExitCommand { query = "" }
            Spacer()
            Picker("Sort", selection: $order) {
                ForEach(PlaylistOrder.available(isLocal: isLocal)) { Text($0.title).tag($0) }
            }
            .fixedSize()
            .clickable()
        }
    }
}

/// One numbered video of a playlist.
struct PlaylistRow: View {
    let number: Int
    let video: Video

    var body: some View {
        HStack(spacing: 10) {
            Text("\(number)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 28, alignment: .trailing)
            VideoRow(video: video)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

extension [Video] {
    /// Title or channel, as Android searches a playlist.
    func matchingPlaylistSearch(_ query: String) -> [Video] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return self }
        return filter { "\($0.title) \($0.channelName)".localizedCaseInsensitiveContains(text) }
    }
}
