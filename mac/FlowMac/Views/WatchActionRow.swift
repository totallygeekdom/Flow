import SwiftUI
import FlowCore

/// The buttons under a video: Android's row, in its order, with its labels. What doesn't fit
/// goes into a More menu. Order and visibility are in Settings > Player & playback.
struct WatchActionRow<LikeDislike: View>: View {
    let video: Video
    let isLive: Bool
    let likeDislike: LikeDislike
    /// Opens "Save to" beside the video. Nil with no side column, so Save is a menu.
    var openSave: (() -> Void)?

    @Environment(LibraryModel.self) private var library
    @Environment(DownloadManager.self) private var downloads
    @Environment(PlayerController.self) private var playerController
    @AppStorage("watchActionOrder") private var order = ""
    @AppStorage("hiddenWatchActions") private var hidden = ""
    @AppStorage("combineShareActions") private var combineShare = true
    @AppStorage("watchActionsIconOnly") private var iconOnly = false
    @AppStorage("videoNotesEnabled") private var videoNotesEnabled = true
    @AppStorage("notesEnabled") private var personalNotes = true
    private var notesEnabled: Bool { personalNotes && videoNotesEnabled }
    @Environment(AppState.self) private var appState
    @AppStorage("aiListReportEnabled") private var reportsAI = false
    @State private var editingNote = false
    @State private var noteDraft = ""

    private var actions: [WatchAction] {
        let row = WatchAction.row(order: order, hidden: hidden, combineShare: combineShare,
                                  notes: notesEnabled, markWatched: !isLive,
                                  reportAI: reportsAI && video.channelId?.isEmpty == false)
        // A file on this Mac has no link and is already here.
        guard LocalMedia.isLocal(video.id) else { return row }
        return row.filter { ![.download, .copyLink, .copyAtTime, .share, .reportAI].contains($0) }
    }

    var body: some View {
        let actions = actions
        // As on YouTube, what doesn't fit goes into a More menu; Android's order is kept.
        ViewThatFits(in: .horizontal) {
            ForEach(Array(stride(from: actions.count, through: 0, by: -1)), id: \.self) { shown in
                HStack(spacing: 8) {
                    ForEach(actions.prefix(shown)) { button($0) }
                    if shown < actions.count {
                        moreMenu(Array(actions.dropFirst(shown)))
                    }
                }
                .fixedSize()
            }
        }
        .controlSize(.large)
        .clickable()
        .popover(isPresented: $editingNote) { noteEditor }
    }

    private func moreMenu(_ actions: [WatchAction]) -> some View {
        Menu {
            ForEach(actions) { menuItem($0) }
        } label: {
            Label("More", systemImage: "ellipsis").labelStyle(.iconOnly)
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .help("More actions")
    }

    @ViewBuilder
    private func menuItem(_ action: WatchAction) -> some View {
        switch action {
        case .likeDislike:
            Button(library.isLiked(video) ? "Remove Like" : "Like") {
                library.toggleLike(video, description: playerController.info?.description)
            }
            Button(library.isDisliked(video) ? "Remove Dislike" : "Dislike") {
                library.toggleDislike(video, description: playerController.info?.description)
            }
        case .save:
            if let openSave {
                Button("Save…", action: openSave)
            } else {
                Menu("Save") { saveItems }
            }
        case .download:
            if downloads.isDownloaded(video.id) {
                Button("Show Downloaded File") { downloads.reveal(video.id) }
            } else {
                switch downloads.state(of: video.id) {
                case .downloading, .preparing, .finishing, .queued, .waiting:
                    Button("Cancel Download") { downloads.cancel(video.id) }
                case .paused:
                    Button("Resume Download") { downloads.resume(video.id) }
                case .failed:
                    Button("Retry Download") { downloads.retry(video) }
                case nil:
                    Button("Download") { downloads.start(video) }
                }
            }
        case .watched:
            let watched = library.data.isWatched(video.id)
            Button(watched ? "Mark Unwatched" : "Mark Watched") { library.setWatched(!watched, video: video) }
        case .share:
            Menu("Share") { shareItems }
        case .copyLink:
            Button("Copy Link") { copy(link()) }
        case .background:
            Button("Play in Background", action: playInBackground)
        case .copyAtTime:
            Button("Copy Link at Current Time") { copy(link(at: currentSecond ?? 0)) }
        case .note:
            Button(library.data.videoNotes[video.id] == nil ? "Add Note" : "Note") { openNote() }
        case .reportAI:
            Button("Report AI Channel…") { library.aiReportVideo = video }
        }
    }

    @ViewBuilder
    private func button(_ action: WatchAction) -> some View {
        switch action {
        case .likeDislike:
            likeDislike
        case .save:
            if let openSave {
                Button(action: openSave) { saveLabel }
                    .help("Save to Watch Later or a playlist")
            } else {
                saveMenu
            }
        case .download:
            downloadButton
        case .watched:
            let watched = library.data.isWatched(video.id)
            Button {
                library.setWatched(!watched, video: video)
            } label: {
                label(watched ? "Watched" : "Mark watched", watched ? "eye.fill" : "eye")
            }
            .help(watched ? "Mark unwatched" : "Mark watched")
        case .share:
            shareButton
        case .copyLink:
            Button { copy(link()) } label: { label("Copy link", "link") }
                .help("Copy link")
        case .copyAtTime:
            Button { copy(link(at: currentSecond ?? 0)) } label: { label("Copy at time", "timer") }
                .help("Copy a link that starts where you are")
        case .note:
            noteButton
        case .background:
            Button(action: playInBackground) { label("Background", "headphones") }
                .help("Keep listening with the video tucked away")
        case .reportAI:
            Button { library.aiReportVideo = video } label: { label("Report AI", "flag") }
                .help("Report this channel to AiSList")
        }
    }

    /// Android's Background button: the page closes and the video plays on, its mini player
    /// tucked against the edge.
    private func playInBackground() {
        guard playerController.info?.video.id == video.id else { return }
        playerController.tucksMiniPlayer = true
        if !playerController.isPlaying { playerController.togglePlayPause() }
        if !appState.path.isEmpty { appState.path.removeLast() }
    }

    private func label(_ title: String, _ symbol: String) -> some View {
        ActionLabel(title: title, symbol: symbol, iconOnly: iconOnly)
    }

    @ViewBuilder
    private var saveItems: some View {
        Toggle("Watch Later", isOn: Binding(
            get: { library.isInWatchLater(video) },
            set: { _ in library.toggleWatchLater(video) }
        ))
        ForEach(library.data.userPlaylists) { playlist in
            Toggle(playlist.name, isOn: Binding(
                get: { playlist.contains(video.id) },
                set: { _ in library.togglePlaylistMembership(video, in: playlist.id) }
            ))
        }
        Divider()
        Button("New Playlist…") { library.nameRequest = PlaylistNameRequest(adding: video) }
    }

    private var saveLabel: some View {
        let saved = library.data.isVideoSaved(video.id)
        return label(saved ? "Saved" : "Save", saved ? "bookmark.fill" : "bookmark")
    }

    private var saveMenu: some View {
        Menu {
            saveItems
        } label: {
            saveLabel
        }
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Save to Watch Later or a playlist")
    }

    @ViewBuilder
    private var downloadButton: some View {
        if downloads.isDownloaded(video.id) {
            Button { downloads.reveal(video.id) } label: { label("Downloaded", "checkmark.circle") }
                .help("Show the file in Finder")
        } else {
            switch downloads.state(of: video.id) {
            case .downloading(let fraction):
                cancelButton("\(Int(fraction * 100))%", fraction: fraction)
            case .preparing:
                cancelButton("Starting…", fraction: nil)
            case .finishing:
                cancelButton("Finishing…", fraction: nil)
            case .queued:
                cancelButton("Queued", fraction: nil)
            case .waiting(let text):
                cancelButton(text, fraction: nil)
            case .paused:
                Button { downloads.resume(video.id) } label: { label("Resume download", "play.circle") }
                    .help("Carry on with the paused download")
            case .failed(let message):
                Button { downloads.retry(video) } label: { label("Retry download", "exclamationmark.triangle") }
                    .help(message)
            case nil:
                Button { downloads.start(video) } label: { label("Download", "arrow.down.circle") }
                    .help("Save this video to watch offline")
            }
        }
    }

    private func cancelButton(_ title: String, fraction: Double?) -> some View {
        Button { downloads.cancel(video.id) } label: {
            HStack(spacing: 6) {
                ProgressView(value: fraction)
                    .progressViewStyle(.circular)
                    .controlSize(.small)
                Text(title).monospacedDigit()
                Image(systemName: "xmark")
            }
        }
        .help("Cancel download")
    }

    @ViewBuilder
    private var shareItems: some View {
        Button("Copy Link") { copy(link()) }
        if !isLive, !video.isShort, let second = currentSecond, second >= 1 {
            Button("Copy Link at \(timeText(second))") { copy(link(at: second)) }
        }
        ShareLink("Share…", item: URL(string: link())!)
    }

    @ViewBuilder
    private var shareButton: some View {
        if combineShare {
            Menu {
                shareItems
            } label: {
                label("Share", "square.and.arrow.up")
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Share")
        } else {
            ShareLink(item: URL(string: link())!) { label("Share", "square.and.arrow.up") }
                .help("Share")
        }
    }

    private var noteButton: some View {
        let note = library.data.videoNotes[video.id]
        return Button { openNote() } label: {
            label(note == nil ? "Add note" : "Note", note == nil ? "note.text.badge.plus" : "note.text")
        }
        .help(note == nil ? "Add note" : "Edit note")
    }

    private func openNote() {
        noteDraft = library.data.videoNotes[video.id] ?? ""
        editingNote = true
    }

    private var noteEditor: some View {
        VStack(alignment: .trailing, spacing: 8) {
            TextEditor(text: $noteDraft)
                .font(.body)
                .frame(width: 320, height: 160)
            HStack {
                if library.data.videoNotes[video.id] != nil {
                    Button("Delete", role: .destructive) {
                        library.setNote("", on: video)
                        editingNote = false
                    }
                }
                Spacer()
                Button("Save") {
                    library.setNote(noteDraft, on: video)
                    editingNote = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(12)
    }

    private var currentSecond: Int? {
        playerController.info?.video.id == video.id ? Int(playerController.currentTime) : nil
    }

    private func link(at second: Int? = nil) -> String {
        "https://www.youtube.com/watch?v=\(video.id)" + (second.map { "&t=\($0)s" } ?? "")
    }

    private func timeText(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// An action button's icon and text, or the icon alone when that setting is on.
private struct ActionLabel: View {
    let title: String
    let symbol: String
    let iconOnly: Bool

    var body: some View {
        if iconOnly {
            Label(title, systemImage: symbol).labelStyle(.iconOnly)
        } else {
            Label(title, systemImage: symbol).labelStyle(.titleAndIcon)
        }
    }
}
