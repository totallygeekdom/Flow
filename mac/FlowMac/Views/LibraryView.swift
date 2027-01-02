import SwiftUI
import FlowCore

struct WatchLaterPage: Hashable {}
struct LikedVideosPage: Hashable {}
struct PlaylistsPage: Hashable {}

/// Android's Library sections, under Android's names so a backup's hidden ones carry over.
/// The music sections wait for music mode.
enum LibrarySection: String, CaseIterable, Identifiable {
    case history = "HISTORY", playlists = "PLAYLISTS", watchLater = "WATCH_LATER", liked = "LIKED_VIDEOS",
         downloads = "DOWNLOADS", savedShorts = "SAVED_SHORTS",
         localMedia = "LOCAL_MEDIA", notes = "NOTES", savedComments = "SAVED_COMMENTS", settings = "SETTINGS"

    var id: String { rawValue }

    static let content: [LibrarySection] = [.history, .playlists, .watchLater, .liked, .downloads, .savedShorts]
    static let settingsAndData: [LibrarySection] = [.localMedia, .notes, .savedComments, .settings]

    var title: String {
        switch self {
        case .history: "History"
        case .playlists: "Playlists"
        case .watchLater: "Watch Later"
        case .liked: "Liked Videos"
        case .downloads: "Downloads"
        case .savedShorts: "Saved Shorts"
        case .localMedia: "Local media"
        case .notes: "Notes"
        case .savedComments: "Saved comments"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .history: "clock.arrow.circlepath"
        case .playlists: "list.and.film"
        case .watchLater: "clock"
        case .liked: "hand.thumbsup"
        case .downloads: "arrow.down.circle"
        case .savedShorts: "play.square.stack"
        case .localMedia: "play.rectangle.on.rectangle"
        case .notes: "note.text"
        case .savedComments: "text.bubble"
        case .settings: "gearshape"
        }
    }

    static func hidden(_ stored: String) -> Set<LibrarySection> {
        Set(stored.split(separator: ",").compactMap { LibrarySection(rawValue: String($0)) })
    }
}

/// How many videos a shelf shows before its page has to be opened.
private let shelfLimit = 20

/// Android's Library: a shelf under each section, or a plain list of them with Library previews off.
struct LibraryView: View {
    @Environment(LibraryModel.self) private var library
    @Environment(DownloadManager.self) private var downloads
    @AppStorage("libraryShelfPreviews") private var previews = true
    @AppStorage("hiddenLibrarySections") private var hiddenStored = ""
    @AppStorage("shortsContentEnabled") private var shortsEnabled = true
    @AppStorage("notesEnabled") private var notesEnabled = true

    private var content: [LibrarySection] {
        let hidden = LibrarySection.hidden(hiddenStored)
        return LibrarySection.content.filter { !hidden.contains($0) && (shortsEnabled || $0 != .savedShorts) }
    }

    private var settingsAndData: [LibrarySection] {
        let hidden = LibrarySection.hidden(hiddenStored)
        return LibrarySection.settingsAndData.filter { !hidden.contains($0) && (notesEnabled || $0 != .notes) }
    }

    private var playlists: [UserPlaylist] {
        library.data.userPlaylists.filter { $0.name != LibraryData.savedShortsName }
    }

    private var savedShorts: [Video] { library.data.savedShortsPlaylist?.videos ?? [] }

    private var isEmpty: Bool {
        library.data.history.isEmpty && playlists.isEmpty && library.data.savedPlaylists.isEmpty
            && library.data.watchLater.isEmpty && library.data.liked.isEmpty && downloads.items.isEmpty
            && savedShorts.isEmpty
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                RecapEntryRow()
                if !previews {
                    group("Your content", content)
                } else if isEmpty {
                    ContentUnavailableView("Your library is empty", systemImage: "rectangle.stack",
                        description: Text("Videos you watch, like, save or download will collect here."))
                } else {
                    ForEach(content) { shelf($0) }
                }
                // An empty library has no shelves, but Downloads can still be opened.
                let extra: [LibrarySection] = previews && isEmpty && content.contains(.downloads) ? [.downloads] : []
                group("Settings & data", extra + settingsAndData)
            }
            .padding(16)
        }
        .pageTitle("Library")
    }

    @ViewBuilder
    private func group(_ title: String, _ sections: [LibrarySection]) -> some View {
        if !sections.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline).foregroundStyle(.tint)
                ForEach(sections) { section in
                    link(section) {
                        Label {
                            Text(section.title)
                            Text(subtitle(section)).foregroundStyle(.secondary)
                        } icon: {
                            Image(systemName: section.symbol)
                        }
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                }
            }
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
    }

    /// A row or shelf title that opens its section's page.
    @ViewBuilder
    private func link<Content: View>(_ section: LibrarySection, @ViewBuilder label: () -> Content) -> some View {
        Group {
            switch section {
            case .history: NavigationLink(value: HistoryPage(), label: label)
            case .playlists: NavigationLink(value: PlaylistsPage(), label: label)
            case .watchLater: NavigationLink(value: WatchLaterPage(), label: label)
            case .liked: NavigationLink(value: LikedVideosPage(), label: label)
            case .downloads: NavigationLink(value: DownloadsPage(), label: label)
            case .savedShorts: NavigationLink(value: SavedShortsPage(), label: label)
            case .localMedia: NavigationLink(value: LocalMediaPage(), label: label)
            case .notes: NavigationLink(value: NotesPage(), label: label)
            case .savedComments: NavigationLink(value: SavedCommentsPage(), label: label)
            case .settings: SettingsButton(label: label)
            }
        }
        .buttonStyle(.plain)
        .clickable()
    }

    private func subtitle(_ section: LibrarySection) -> String {
        func count(_ number: Int, _ word: String) -> String { "\(number) \(word)\(number == 1 ? "" : "s")" }
        return switch section {
        case .history: count(library.data.history.count, "item")
        case .playlists: count(playlists.count + library.data.savedPlaylists.count, "playlist")
        case .watchLater: count(library.data.watchLater.count, "video")
        case .liked: count(library.data.liked.count, "video")
        case .downloads: count(downloads.items.count, "video")
        case .savedShorts: count(savedShorts.count, "Short")
        case .localMedia: "Play videos on this Mac"
        case .notes: library.data.notes.isEmpty ? "Your notes on channels and videos"
            : count(library.data.notes.count, "note")
        case .savedComments: library.data.savedComments.isEmpty ? "Comments you kept with the thumb"
            : count(library.data.savedComments.count, "saved comment")
        case .settings: "Playback, downloads, appearance and data"
        }
    }

    // MARK: Shelves

    @ViewBuilder
    private func shelf(_ section: LibrarySection) -> some View {
        switch section {
        case .history:
            videoShelf(section, library.data.history.lazy.map(\.video)
                .filter { shortsEnabled || $0.isShort != true }.prefix(shelfLimit).map { $0 })
        case .watchLater:
            videoShelf(section, Array(library.data.watchLater.prefix(shelfLimit)))
        case .liked:
            videoShelf(section, Array(library.data.liked.prefix(shelfLimit)))
        case .downloads:
            // Shown even when empty, saying why, as on Android.
            let videos = downloads.items.sorted { $0.date > $1.date }.prefix(shelfLimit).map(\.video)
            titled(section) {
                if videos.isEmpty {
                    Text(downloads.jobs.isEmpty ? "No downloads yet" : "In progress").foregroundStyle(.secondary)
                } else {
                    cards(videos)
                }
            }
        case .playlists:
            let ordered = library.listOrder.sorted(playlists)
            let saved = library.listOrder.sorted(library.data.savedPlaylists)
            if !ordered.isEmpty || !saved.isEmpty {
                titled(section) {
                    row {
                        ForEach(ordered.prefix(shelfLimit)) { UserPlaylistCard(playlist: $0).frame(width: 220) }
                        ForEach(saved.prefix(max(0, shelfLimit - ordered.count))) {
                            SavedPlaylistCard(playlist: $0).frame(width: 220)
                        }
                    }
                }
            }
        case .savedShorts:
            let shorts = savedShorts
            if !shorts.isEmpty {
                titled(section) {
                    row {
                        ForEach(Array(shorts.prefix(shelfLimit).enumerated()), id: \.element.id) { index, short in
                            ShortsLink(ShortsSelection(shorts: shorts, index: index)) {
                                ShortCard(video: short)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                VideoMenuItems(video: short) {
                                    Button("Remove from Saved Shorts", systemImage: "trash", role: .destructive) {
                                        library.unsaveShort(short)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        case .localMedia, .notes, .savedComments, .settings:
            EmptyView()
        }
    }

    @ViewBuilder
    private func videoShelf(_ section: LibrarySection, _ videos: [Video]) -> some View {
        if !videos.isEmpty {
            titled(section) { cards(videos) }
        }
    }

    private func titled<Content: View>(_ section: LibrarySection, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            link(section) {
                ShelfHeading { Label(section.title, systemImage: section.symbol).font(.title3.weight(.semibold)) }
            }
            .tooltip("Show all")
            content()
        }
    }

    private func row<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ScrollView(.horizontal) {
            // Not lazy: a lazy row takes its height from its first cards, and a later card with a
            // longer title would have its picture shrunk to fit. A shelf holds 20 at most.
            HStack(alignment: .top, spacing: 14) { content() }
        }
        .pageRow()
    }

    private func cards(_ videos: [Video]) -> some View {
        row {
            ForEach(videos) { VideoGridCell(video: $0).frame(width: 220) }
        }
    }
}

/// A playlist of yours as a card.
struct UserPlaylistCard: View {
    let playlist: UserPlaylist

    var body: some View {
        NavigationLink(value: playlist) {
            CollectionCard(title: playlist.name, details: "\(playlist.videos.count) videos", url: playlist.coverURL)
        }
        .buttonStyle(.plain)
        .clickable()
    }
}

/// A playlist saved from YouTube as a card.
struct SavedPlaylistCard: View {
    let playlist: Playlist

    var body: some View {
        NavigationLink(value: playlist) {
            CollectionCard(title: playlist.title, details: "Saved", url: playlist.thumbnailURL)
        }
        .buttonStyle(.plain)
        .clickable()
    }
}

private struct CollectionCard: View {
    let title: String
    let details: String
    let url: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    AsyncImage(url: url) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: {
                        Rectangle().fill(.quaternary)
                            .overlay { Image(systemName: "list.and.film").foregroundStyle(.secondary) }
                    }
                }
                .thumbnailShape()
            Text(title).font(.headline).lineLimit(2)
            Text(details).font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}

/// Android's Playlists page: yours and the saved ones, filtered and sorted, as a grid or a list.
struct PlaylistsView: View {
    private enum Ownership: String, CaseIterable {
        case all = "All", owned = "Yours", saved = "Saved"
    }

    @Environment(LibraryModel.self) private var library
    /// Android's "playlists_compact_layout": a list instead of the grid.
    @AppStorage("playlistsCompactLayout") private var compact = false
    /// Android's "Playlist cards": the list layout as cards with a play button.
    @AppStorage("playlistCompactCards") private var compactCards = false
    @Environment(AppState.self) private var appState
    @Environment(PlayerController.self) private var playerController
    @State private var ownership = Ownership.all
    @State private var deleting: UserPlaylist?
    @State private var merging = false

    var body: some View {
        @Bindable var library = library
        let order = library.listOrder
        let owned = ownership == .saved ? []
            : order.sorted(library.data.userPlaylists.filter { $0.name != LibraryData.savedShortsName })
        let saved = ownership == .owned ? [] : order.sorted(library.data.savedPlaylists)
        Group {
            if owned.isEmpty && saved.isEmpty {
                ContentUnavailableView("No playlists found", systemImage: "list.and.film")
                    .frame(maxHeight: .infinity)
            } else if compact && compactCards {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 10)], spacing: 10) {
                        ForEach(owned) { playlist in
                            cardRow(PlaylistLink(playlist: playlist), videos: playlist.videos, title: playlist.name,
                                    source: .playlist(playlist.id))
                                .contextMenu { menu(playlist) }
                        }
                        ForEach(saved) { playlist in
                            cardRow(savedRow(playlist))
                        }
                    }
                    .padding([.horizontal, .bottom])
                }
            } else if compact {
                List {
                    ForEach(owned) { playlist in
                        PlaylistLink(playlist: playlist).contextMenu { menu(playlist) }
                    }
                    .onMove(perform: order == .custom && ownership == .owned ? { from, to in
                        var ids = owned.map(\.id)
                        ids.move(fromOffsets: from, toOffset: to)
                        library.orderPlaylists(ids)
                    } : nil)
                    ForEach(saved) { savedRow($0) }
                    .onMove(perform: order == .custom && ownership == .saved ? { from, to in
                        var ids = saved.map(\.id)
                        ids.move(fromOffsets: from, toOffset: to)
                        library.orderSavedPlaylists(ids)
                    } : nil)
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 200, maximum: 300), spacing: 16, alignment: .top)],
                              spacing: 18) {
                        ForEach(owned) { playlist in
                            UserPlaylistCard(playlist: playlist).contextMenu { menu(playlist) }
                        }
                        ForEach(saved) { SavedPlaylistCard(playlist: $0) }
                    }
                    .padding([.horizontal, .bottom])
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .topBar {
            HStack {
                Picker("Show", selection: $ownership) {
                    ForEach(Ownership.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.large)
                .labelsHidden()
                .fixedSize()
                FilterMenu(title: order == .custom ? "Drag playlists in the list to reorder them" : "Sort playlists",
                           current: title(of: order), selection: $library.listOrder) {
                    ForEach(PlaylistListOrder.allCases) { Text(title(of: $0)).tag($0) }
                }
                Spacer()
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        .pageTitle("Playlists")
        .pageToolbar {
            IconButton("Import playlists", systemImage: "square.and.arrow.down") {
                let chosen = PlaylistFiles.choose()
                if !chosen.isEmpty { library.importPlaylists(chosen) }
            }
            IconButton("Export all playlists", systemImage: "square.and.arrow.up") {
                let files = library.exportablePlaylists
                guard let count = PlaylistFiles.saveAll(files) else { return }
                library.announce("Exported \(count) playlist\(count == 1 ? "" : "s")")
            }
            IconButton("New playlist", systemImage: "plus") { library.nameRequest = PlaylistNameRequest() }
            IconButton("Merge playlists", systemImage: "arrow.triangle.merge") { merging = true }
                .disabled(library.data.userPlaylists.filter { $0.name != LibraryData.savedShortsName }.count
                    + library.data.savedPlaylists.count < 2)
            IconButton(compact ? "Show as grid" : "Show as list",
                       systemImage: compact ? "square.grid.2x2" : "list.bullet") { compact.toggle() }
        }
        .sheet(isPresented: $merging) { MergePlaylistsSheet() }
        .confirmationDialog("Delete \"\(deleting?.name ?? "")\"?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { playlist in
            Button("Delete", role: .destructive) { library.deletePlaylist(playlist.id) }
        }
    }

    private func savedRow(_ playlist: Playlist) -> some View {
        NavigationLink(value: playlist) {
            Label {
                Text(playlist.title)
                Text("Saved").foregroundStyle(.secondary)
            } icon: {
                PlaylistThumbnail(url: playlist.thumbnailURL, symbol: "list.bullet.rectangle")
            }
            .clickable()
        }
    }

    /// One playlist as a card; yours can be played from it.
    private func cardRow(_ row: some View, videos: [Video] = [], title: String = "",
                         source: LocalList? = nil) -> some View {
        HStack {
            row.buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .leading)
            if !videos.isEmpty {
                IconButton("Play \(title)", systemImage: "play.circle") {
                    let start = playerController.queue.set(videos, startIndex: 0, title: title, shuffle: false)
                    playerController.queue.source = source
                    if let start { appState.open(start) }
                }
                .buttonStyle(.borderless)
                .font(.title2)
                .clickable()
            }
        }
        .padding(10)
        .panelSurface()
    }

    @ViewBuilder
    private func menu(_ playlist: UserPlaylist) -> some View {
        Button("Rename…") { library.nameRequest = PlaylistNameRequest(renaming: playlist) }
        Button("Delete…", role: .destructive) { deleting = playlist }
    }

    private func title(of order: PlaylistListOrder) -> String {
        switch order {
        case .newest: "Newest first"
        case .oldest: "Oldest first"
        case .name: "Name"
        case .custom: "Custom order"
        }
    }
}
