import FlowCore
import SwiftUI

/// The Downloads page, pushed from Library.
struct DownloadsPage: Hashable {}

/// Android's Downloads screen: what's still downloading, then everything saved, with search,
/// sorting, a storage summary and deleting several at once.
struct DownloadsView: View {
    @Environment(DownloadManager.self) private var downloads
    @Environment(PlayerController.self) private var player
    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @AppStorage("downloadsStorageCard", store: .standard) private var showsStorage = true
    @AppStorage("downloadsConfirmDelete", store: .standard) private var confirmsDelete = true
    @AppStorage("downloadsSort", store: .standard) private var sort = "NEWEST"
    @State private var search = ""
    @State private var selection: Set<String> = []
    @State private var deleting: Set<String> = []
    @State private var confirmingCancelAll = false
    @State private var cancelling: DownloadManager.Job?
    @AppStorage(DownloadFolder.pathKey, store: .standard) private var chosenFolder = ""
    /// The downloaded playlist the list is narrowed to.
    @State private var collection: String?
    @State private var removing: DownloadManager.Collection?

    private var shown: [DownloadManager.Item] {
        var listed = downloads.items
        if let collection, let order = downloads.collection(collection)?.videoIds {
            // A playlist keeps its own order.
            let byId = Dictionary(listed.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            listed = order.compactMap { byId[$0] }
        }
        let matching = search.isEmpty ? listed : listed.filter {
            "\($0.title) \($0.channelName)".localizedCaseInsensitiveContains(search)
        }
        if collection != nil { return matching }
        switch sort {
        case "OLDEST": return matching.sorted { $0.date < $1.date }
        case "LARGEST": return matching.sorted { $0.fileSize > $1.fileSize }
        case "TITLE": return matching.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        case "CHANNEL": return matching.sorted { $0.channelName.localizedCaseInsensitiveCompare($1.channelName) == .orderedAscending }
        default: return matching.sorted { $0.date > $1.date }
        }
    }

    static func found(_ count: Int) -> String {
        "Found \(count) download\(count == 1 ? "" : "s") from an earlier install"
    }

    /// The folder you picked can't be written to any more, as after a reinstall.
    private var folderIsLost: Bool {
        !chosenFolder.isEmpty && DownloadFolder.current.path != chosenFolder
    }

    private var lostFolder: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Choose your download folder again", systemImage: "folder.badge.questionmark").font(.headline)
            Text("Flow lost access to the folder you picked for downloads. Choose it again to find your earlier downloads and keep saving there.")
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Not Now") { chosenFolder = "" }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .clickable()
                Button("Choose Folder…") {
                    let panel = NSOpenPanel()
                    panel.canChooseDirectories = true
                    panel.canChooseFiles = false
                    guard panel.runModal() == .OK, let url = panel.url else { return }
                    DownloadFolder.choose(url)
                    chosenFolder = url.path
                    Task {
                        let found = await downloads.findEarlier()
                        if found > 0 { library.announce(DownloadsView.found(found)) }
                    }
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .clickable()
            }
        }
        .padding(.vertical, 6)
    }

    var body: some View {
        List(selection: $selection) {
            if folderIsLost { lostFolder }
            if showsStorage { storage }
            if !downloads.collections.isEmpty { playlists }
            if !downloads.jobs.isEmpty {
                Section {
                    ForEach(downloads.jobs) { job in DownloadJobRow(job: job) { cancelling = job } }
                } header: {
                    HStack {
                        Text("Downloading")
                        Spacer()
                        Button("Cancel All") { confirmingCancelAll = true }
                            .buttonStyle(.glass)
                            .buttonBorderShape(.capsule)
                            .controlSize(.small)
                    }
                }
            }
            Section(collection.flatMap { downloads.collection($0)?.title } ?? "Downloaded") {
                if shown.isEmpty {
                    Text(search.isEmpty ? "Videos you download will appear here." : "No matches.")
                        .foregroundStyle(.secondary)
                }
                ForEach(shown) { item in
                    row(item)
                        .swipeActions {
                            // As on Android, swiping skips the question. The file goes to the Trash.
                            Button("Delete", role: .destructive) { remove([item.id]) }
                        }
                }
            }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            let items = downloads.items.filter { ids.contains($0.id) }
            if items.count == 1, let item = items.first {
                // Android's video menu, with what a downloaded file adds.
                Button("Play", systemImage: "play") { play(item) }
                Button("Open in Another App") { downloads.open(item) }
                Button("Show in Finder") { downloads.reveal(item.id) }
                Divider()
                VideoMenuItems(video: item.video) {
                    Button("Delete…", systemImage: "trash", role: .destructive) { delete(ids) }
                }
            } else if !items.isEmpty {
                Button("Delete…", role: .destructive) { delete(ids) }
            }
        } primaryAction: { ids in
            if let item = shown.first(where: { ids.contains($0.id) }) { play(item) }
        }
        .task {
            let found = await downloads.findEarlierOnce()
            if found > 0 { library.announce(DownloadsView.found(found)) }
        }
        .onDeleteCommand { delete(selection) }
        .pageSearch(text: $search, prompt: "Search downloads")
        .pageTitle("Downloads")
        .pageToolbar {
            Menu {
                Picker("Sort", selection: $sort) {
                    Text("Newest first").tag("NEWEST")
                    Text("Oldest first").tag("OLDEST")
                    Text("Largest first").tag("LARGEST")
                    Text("Title").tag("TITLE")
                    Text("Channel").tag("CHANNEL")
                }
                .pickerStyle(.inline)
            } label: {
                Label("Sort downloads", systemImage: "arrow.up.arrow.down")
            }
            .hoverHelp("Sort downloads")
            ToolbarIconButton("Select all downloads", systemImage: "checklist") {
                selection = selection.count == shown.count ? [] : Set(shown.map(\.id))
            }
            .disabled(shown.isEmpty)
            ToolbarIconButton("Delete selected", systemImage: "trash") { delete(selection) }
                .disabled(selection.isEmpty)
        }
        .confirmationDialog(
            deleting.count == 1 ? "Delete this download?" : "Delete \(deleting.count) downloads?",
            isPresented: Binding(get: { !deleting.isEmpty }, set: { if !$0 { deleting = [] } })
        ) {
            Button("Move to Trash", role: .destructive) { remove(deleting) }
        }
        .confirmationDialog(
            "Remove \(removing?.title ?? "")?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
        ) {
            Button("Delete Downloads", role: .destructive) { removeCollection(deleteFiles: true) }
            Button("Keep Files") { removeCollection(deleteFiles: false) }
        } message: {
            Text("Its downloads are deleted too, unless another downloaded playlist holds them.")
        }
        .confirmationDialog(
            "Delete this download?",
            isPresented: Binding(get: { cancelling != nil }, set: { if !$0 { cancelling = nil } })
        ) {
            Button("Delete", role: .destructive) {
                if let cancelling { downloads.cancel(cancelling.id) }
            }
        } message: {
            Text("\(cancelling?.video.title ?? "") will be removed from this device.")
        }
        .confirmationDialog("Cancel every unfinished download?", isPresented: $confirmingCancelAll) {
            Button("Cancel Downloads", role: .destructive) { downloads.cancelAll() }
        }
    }

    /// As on Android, the downloads play as a playlist from the one you picked.
    private func play(_ item: DownloadManager.Item) {
        let videos = shown.map(\.video)
        let index = videos.firstIndex { $0.id == item.id } ?? 0
        if let start = player.queue.set(videos, startIndex: index, title: "Downloads", shuffle: false) {
            appState.open(start)
        }
    }

    private func delete(_ ids: Set<String>) {
        let ids = ids.intersection(downloads.items.map(\.id))
        guard !ids.isEmpty else { return }
        if confirmsDelete {
            deleting = ids
        } else {
            remove(ids)
        }
    }

    private func remove(_ ids: Set<String>) {
        let undo = downloads.remove(ids)
        selection = []
        library.announce(ids.count == 1 ? "Download deleted" : "\(ids.count) downloads deleted", undo: undo)
    }

    private func removeCollection(deleteFiles: Bool) {
        if let removing { downloads.removeCollection(removing.id, deleteFiles: deleteFiles) }
        collection = nil
    }

    private var playlists: some View {
        Section("Playlists") {
            ScrollView(.horizontal) {
                HStack {
                    ForEach(downloads.collections) { list in
                        let saved = list.videoIds.filter { downloads.isDownloaded($0) }.count
                        Button { collection = collection == list.id ? nil : list.id } label: {
                            VStack(alignment: .leading) {
                                Text(list.title).lineLimit(1)
                                Text("\(saved) of \(list.videoIds.count - list.excluded.count) videos")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(8)
                            .frame(width: 180, alignment: .leading)
                            .background(collection == list.id ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.06),
                                        in: .rect(cornerRadius: Design.panelRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .contextMenu { Button("Remove Downloads…", role: .destructive) { removing = list } }
                    }
                }
            }
        }
    }

    private var storage: some View {
        let used = downloads.items.reduce(0) { $0 + $1.fileSize }
        let free = DownloadFolder.freeBytes(at: DownloadFolder.current)
        return HStack {
            Label("\(format(used)) used", systemImage: "internaldrive")
            Spacer()
            Text("\(format(free)) free").foregroundStyle(.secondary)
        }
    }

    private func format(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func row(_ item: DownloadManager.Item) -> some View {
        let missing = !FileManager.default.fileExists(atPath: item.path)
        return HStack(spacing: 10) {
            AsyncImage(url: item.thumbnail ?? URL(string: "https://i.ytimg.com/vi/\(item.id)/mqdefault.jpg")) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Color.primary.opacity(0.08)
            }
            .frame(width: 96, height: 54)
            .overlay(alignment: .bottom) { WatchedBar(videoId: item.id) }
            .thumbnailShape(Design.rowThumbnailRadius)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(2)
                Text(item.channelName).font(.caption).foregroundStyle(.secondary)
                Text(missing ? "File is missing" : [item.quality, format(item.fileSize),
                                                    item.date.formatted(.relative(presentation: .named))]
                    .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// One unfinished download, with its pause, resume, retry and cancel buttons.
struct DownloadJobRow: View {
    let job: DownloadManager.Job
    /// Android asks before cancelling a download.
    var cancel: (() -> Void)?
    @Environment(DownloadManager.self) private var downloads

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(job.video.title).lineLimit(1)
                switch downloads.state(of: job.id) {
                case .downloading(let fraction): progress(fraction, "\(Int(fraction * 100))%")
                case .paused(let fraction): progress(fraction, "Paused")
                case .preparing: status("Preparing…")
                case .finishing: status("Finishing…")
                case .queued: status("Queued")
                case .waiting(let text): status(text)
                case .failed(let message): Text(message).font(.caption).foregroundStyle(.red).lineLimit(2)
                case nil: EmptyView()
                }
            }
            Spacer()
            switch downloads.state(of: job.id) {
            case .paused: IconButton("Resume", systemImage: "play.circle") { downloads.resume(job.id) }
            case .failed: IconButton("Retry", systemImage: "arrow.clockwise.circle") { downloads.resume(job.id) }
            case .finishing: EmptyView()
            default: IconButton("Pause", systemImage: "pause.circle") { downloads.pause(job.id) }
            }
            IconButton("Cancel download", systemImage: "xmark.circle") {
                if let cancel { cancel() } else { downloads.cancel(job.id) }
            }
        }
        .buttonStyle(.borderless)
    }

    private func status(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }

    private func progress(_ fraction: Double, _ text: String) -> some View {
        HStack {
            ProgressView(value: min(max(fraction, 0), 1)).frame(maxWidth: 220)
            status(text)
        }
    }
}
