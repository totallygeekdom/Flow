import SwiftUI
import FlowCore
import UniformTypeIdentifiers
import CoreImage.CIFilterBuiltins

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

/// Android's tablet playlist page: the cover, title and buttons in a 360-wide rounded pane tinted
/// from the cover, beside the videos. A narrow window puts them on top of the list.
struct PlaylistPanes<Header: View, Rows: View>: View {
    let coverURL: URL?
    @ViewBuilder let header: Header
    /// Given whether the header belongs at the top of the list, and how much of its left side the
    /// pane covers, which the rows have to stay clear of.
    @ViewBuilder let rows: (_ showsHeader: Bool, _ covered: CGFloat) -> Rows

    var body: some View {
        GeometryReader { space in
            let wide = space.size.width >= 840
            // The videos keep one place in the layout at every width. Swapping in another copy
            // of their List while the window was being resized crashed the app.
            // The pane lies over the list, not beside it or as its safe area inset: macOS blurs
            // behind the title bar only as far as the scroll view's content reaches.
            rows(!wide, wide ? 372 : 0)
                .overlay(alignment: .leading) {
                    if wide {
                        ScrollView { header.padding(20) }
                            .frame(width: 360)
                            .background { ArtworkTint(url: coverURL) }
                            .clipShape(.rect(cornerRadius: Design.panelRadius, style: .continuous))
                            .padding([.leading, .vertical], 12)
                    }
                }
        }
    }
}

/// The cover's average colour, washed over the header pane, as Android tints it.
private struct ArtworkTint: View {
    let url: URL?
    @State private var color: Color?

    var body: some View {
        Rectangle()
            .fill(color.map { AnyShapeStyle($0.opacity(0.22)) } ?? AnyShapeStyle(.quaternary.opacity(0.5)))
            .task(id: url) { color = await Self.average(of: url) }
    }

    private static func average(of url: URL?) async -> Color? {
        guard let url, let (data, _) = try? await URLSession.shared.data(from: url),
              let image = CIImage(data: data) else { return nil }
        let filter = CIFilter.areaAverage()
        filter.inputImage = image
        filter.extent = image.extent
        guard let output = filter.outputImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext().render(output, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        let average = NSColor(srgbRed: Double(pixel[0]) / 255, green: Double(pixel[1]) / 255,
                              blue: Double(pixel[2]) / 255, alpha: 1)
        // An average comes out muddy, so it is made a little stronger.
        return Color(hue: average.hueComponent, saturation: min(1, average.saturationComponent * 1.6),
                     brightness: max(0.5, average.brightnessComponent))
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
                .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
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
            Image(systemName: "text.badge.plus").roundIconLabel()
        }
        .roundGlass()
        .tooltip("Add all to playlist")
        .clickable()
    }
}

/// Play All and Shuffle, sharing the header's width.
struct PlayButtons: View {
    let playAll: () -> Void
    let shuffle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: playAll) {
                Label("Play All", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .clickable()
            Button(action: shuffle) {
                Label("Shuffle", systemImage: "shuffle").frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .clickable()
        }
        .buttonBorderShape(.capsule)
        .controlSize(.large)
    }
}

/// Search within the playlist and its sort order, both in the title bar.
private struct PlaylistSearchAndSort: ViewModifier {
    @Binding var query: String
    @Binding var order: PlaylistOrder
    let isLocal: Bool
    @FocusState private var isSearching: Bool

    func body(content: Content) -> some View {
        content
            .searchable(text: $query, placement: .toolbar, prompt: "Search in playlist")
            .searchFocused($isSearching)
            .pageToolbar {
                Menu {
                    Picker("Sort", selection: $order) {
                        ForEach(PlaylistOrder.available(isLocal: isLocal)) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
                .menuIndicator(.hidden)
                .tooltip("Sort: \(order.title)")
                .clickable()
            }
            .background {
                Button("Find") { isSearching = true }
                    .keyboardShortcut("f", modifiers: .command)
                    .hidden()
            }
    }
}

extension View {
    func playlistSearchAndSort(query: Binding<String>, order: Binding<PlaylistOrder>, isLocal: Bool) -> some View {
        modifier(PlaylistSearchAndSort(query: query, order: order, isLocal: isLocal))
    }
}

/// One video of a playlist. No number or divider, as on Android; the row lights up under the
/// pointer instead. Flat on purpose: glass on hundreds of rows makes scrolling stutter.
struct PlaylistRow: View {
    let video: Video
    @State private var isHovering = false

    var body: some View {
        VideoRow(video: video)
            .padding(.horizontal, 8)
            .background(.quaternary.opacity(isHovering ? 0.6 : 0), in: .rect(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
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
