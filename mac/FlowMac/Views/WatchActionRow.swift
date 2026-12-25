import SwiftUI
import FlowCore

/// The buttons under a video: Android's row, in its order, with its labels. What doesn't fit
/// goes into a More menu. Order and visibility are in Settings > Player & playback.
struct WatchActionRow<LikeDislike: View>: View {
    let video: Video
    let isLive: Bool
    let likeDislike: LikeDislike
    /// Which side of its space the row sits on.
    var alignment: Alignment = .leading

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
    /// The width the row has, and what each button needs, to know how many fit.
    @State private var rowWidth: CGFloat = 0
    @State private var buttonWidths: [WatchAction: CGFloat] = [:]
    /// The Share button on screen (or More, when Share has folded into it), to open the picker at.
    @State private var shareAnchor = ShareAnchor.Holder()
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
        let shown = fitting(actions)
        // As on YouTube, what doesn't fit goes into a More menu; Android's order is kept.
        HStack(spacing: 8) {
            ForEach(actions.prefix(shown)) { action in
                // Like and Dislike are already one capsule of their own.
                if action == .likeDislike {
                    button(action)
                } else if action == .share {
                    button(action).glassPill().background(ShareAnchor(holder: shareAnchor))
                } else {
                    button(action).glassPill()
                }
            }
            if shown < actions.count {
                let folded = Array(actions.dropFirst(shown))
                if folded.contains(.share) {
                    moreMenu(folded).background(ShareAnchor(holder: shareAnchor))
                } else {
                    moreMenu(folded)
                }
            }
        }
        .fixedSize()
        .frame(minWidth: 0, maxWidth: .infinity, alignment: alignment)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
        // An unseen copy at its natural size, to measure each button. Its size never follows the
        // window's, so resizing doesn't lay every possible row out again (that froze the app).
        .background(alignment: .leading) {
            HStack(spacing: 8) {
                ForEach(actions) { action in
                    button(action)
                        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { buttonWidths[action] = $0 }
                }
            }
            .fixedSize()
            .hidden()
            .accessibilityHidden(true)
        }
        // For the unseen copy too: plain labels, so it measures what the visible row draws.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .clickable()
        .popover(isPresented: $editingNote) { noteEditor }
    }

    /// How many buttons, from the first, fit beside the More menu.
    private func fitting(_ actions: [WatchAction]) -> Int {
        let widths = actions.map { buttonWidths[$0] ?? 0 }
        if widths.reduce(0, +) + 8 * CGFloat(max(actions.count - 1, 0)) <= rowWidth { return actions.count }
        var left = rowWidth - 48  // the More button
        var count = 0
        for width in widths {
            left -= width + 8
            if left < 0 { break }
            count += 1
        }
        return count
    }

    private func moreMenu(_ actions: [WatchAction]) -> some View {
        Menu {
            ForEach(actions) { menuItem($0) }
        } label: {
            Image(systemName: "ellipsis")
                .frame(width: 16)
                .pillLabel()
        }
        .glassPill()
        .help("More actions")
        .accessibilityLabel("More actions")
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
            Menu("Save to Playlist") { SaveMenuItems(video: video) }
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
            saveMenu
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
                .help("Keep listening without the picture")
        case .reportAI:
            Button { library.aiReportVideo = video } label: { label("Report AI", "flag") }
                .help("Report this channel to AiSList")
        }
    }

    /// Android's Background button: the page closes and the video plays on as sound only, its
    /// mini player tucked against the edge.
    private func playInBackground() {
        guard playerController.info?.video.id == video.id else { return }
        playerController.playSoundOnly()
        if !playerController.isPlaying { playerController.togglePlayPause() }
        if !appState.path.isEmpty { appState.path.removeLast() }
    }

    private func label(_ title: String, _ symbol: String) -> some View {
        ActionLabel(title: title, symbol: symbol, iconOnly: iconOnly)
    }

    private var saveLabel: some View {
        let saved = library.data.isVideoSaved(video.id)
        return label(saved ? "Saved" : "Save", saved ? "bookmark.fill" : "bookmark")
    }

    private var saveMenu: some View {
        Menu {
            SaveMenuItems(video: video)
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
            .pillLabel()
        }
        .help("Cancel download")
    }

    @ViewBuilder
    private var shareItems: some View {
        Button("Copy Link") { copy(link()) }
        if !isLive, !video.isShort {
            // Its own view, so only this item follows the clock and not the whole row.
            CopyAtTimeItem(videoId: video.id) { second in copy(link(at: second)) }
        }
        // Not a ShareLink: from inside a menu its picker has nowhere to open and lands at the top
        // of the window.
        Button("Share…") { showSharePicker() }
    }

    private func showSharePicker() {
        let item = NSPreviewRepresentingActivityItem(item: URL(string: link())!, title: video.title,
                                                     image: nil, icon: nil)
        // After the menu has closed.
        DispatchQueue.main.async { shareAnchor.show([item]) }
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
            ShareLink(item: URL(string: link())!, preview: SharePreview(video.title)) {
                label("Share", "square.and.arrow.up")
            }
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

    private struct CopyAtTimeItem: View {
        let videoId: String
        let copy: (Int) -> Void
        @Environment(PlayerController.self) private var controller

        var body: some View {
            let second = controller.info?.video.id == videoId ? Int(controller.currentTime) : 0
            if second >= 1 {
                let text = Duration.seconds(second)
                    .formatted(.time(pattern: second >= 3600 ? .hourMinuteSecond : .minuteSecond))
                Button("Copy Link at \(text)") { copy(second) }
            }
        }
    }

    private var currentSecond: Int? {
        playerController.info?.video.id == video.id ? Int(playerController.currentTime) : nil
    }

    private func link(at second: Int? = nil) -> String {
        "https://www.youtube.com/watch?v=\(video.id)" + (second.map { "&t=\($0)s" } ?? "")
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// An action button's icon and text, or the icon alone when that setting is on.
/// An unseen view behind a button, for AppKit's share picker to point at.
private struct ShareAnchor: NSViewRepresentable {
    @MainActor
    final class Holder {
        weak var view: NSView?
        private var picker: NSSharingServicePicker?

        func show(_ items: [Any]) {
            guard let view, view.window != nil else { return }
            picker = NSSharingServicePicker(items: items)
            picker?.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        }
    }

    let holder: Holder

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        holder.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { holder.view = view }
}

private struct ActionLabel: View {
    let title: String
    let symbol: String
    let iconOnly: Bool

    var body: some View {
        Group {
            if iconOnly {
                Label(title, systemImage: symbol).labelStyle(.iconOnly)
            } else {
                Label(title, systemImage: symbol).labelStyle(.titleAndIcon)
            }
        }
        .pillLabel()
    }
}
