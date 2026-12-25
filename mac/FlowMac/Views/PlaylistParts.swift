import SwiftUI
import FlowCore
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
        let ids = SharedEngine.sortedPlaylistIds(videos, order: rawValue)
        let byId = Dictionary(videos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ids.compactMap { byId[$0] }
    }
}

/// The playlist file Android exports, which Flow on a phone can import.
struct PlaylistExport: Transferable {
    let name: String
    let videos: [Video]

    var fileName: String { SharedEngine.playlistFileName(name) }

    var text: String {
        SharedEngine.playlistFileText(name: name, videos: videos)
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
            let wide = space.size.width >= 840
            // The videos keep one place in the layout at every width. Swapping in another copy
            // of their List while the window was being resized crashed the app.
            HStack(spacing: 0) {
                if wide {
                    ScrollView { header.padding(24) }
                        .frame(width: 360)
                    Divider()
                }
                rows(!wide)
            }
        }
    }
}

/// The cover, title, details and buttons of a playlist.
struct PlaylistHeader<Actions: View>: View {
    let title: String
    let details: String
    /// The description you wrote, on your own playlists.
    var about: String?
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
                .thumbnailShape()
                .frame(maxWidth: 360)
            Text(title).font(.title.bold())
            if !details.isEmpty { Text(details).foregroundStyle(.secondary) }
            if let about { Text(about).selectableText() }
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

/// Search within the playlist and its sort order.
struct PlaylistListControls: View {
    @Binding var query: String
    @Binding var order: PlaylistOrder
    let isLocal: Bool

    var body: some View {
        HStack {
            TextField("Search in playlist", text: $query)
                .searchCapsule()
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
