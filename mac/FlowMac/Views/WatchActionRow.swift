import SwiftUI
import FlowCore

/// The buttons under a video: Android's row, in its order, with its labels. It scrolls sideways
/// when the window is too narrow. Order and visibility are in Settings > Player & playback.
struct WatchActionRow<LikeDislike: View>: View {
    let video: Video
    let isLive: Bool
    let likeDislike: LikeDislike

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
    @State private var editingNote = false
    @State private var noteDraft = ""

    private var actions: [WatchAction] {
        let row = WatchAction.row(order: order, hidden: hidden, combineShare: combineShare,
                                  notes: notesEnabled, markWatched: !isLive)
        // A file on this Mac has no link and is already here.
        guard LocalMedia.isLocal(video.id) else { return row }
        return row.filter { ![.download, .copyLink, .copyAtTime, .share].contains($0) }
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(actions) { button($0) }
            }
            .controlSize(.large)
            .clickable()
        }
        .scrollIndicators(.never)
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
        }
    }

    private func label(_ title: String, _ symbol: String) -> some View {
        ActionLabel(title: title, symbol: symbol, iconOnly: iconOnly)
    }

    private var saveMenu: some View {
        let saved = library.data.isVideoSaved(video.id)
        return Menu {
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
        } label: {
            label(saved ? "Saved" : "Save", saved ? "bookmark.fill" : "bookmark")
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
    private var shareButton: some View {
        if combineShare {
            Menu {
                Button("Copy Link") { copy(link()) }
                if !isLive, !video.isShort, let second = currentSecond, second >= 1 {
                    Button("Copy Link at \(timeText(second))") { copy(link(at: second)) }
                }
                ShareLink("Share…", item: URL(string: link())!)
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
        return Button {
            noteDraft = note ?? ""
            editingNote = true
        } label: {
            label(note == nil ? "Add note" : "Note", note == nil ? "note.text.badge.plus" : "note.text")
        }
        .help(note == nil ? "Add note" : "Edit note")
        .popover(isPresented: $editingNote) {
            VStack(alignment: .trailing, spacing: 8) {
                TextEditor(text: $noteDraft)
                    .font(.body)
                    .frame(width: 320, height: 160)
                HStack {
                    if note != nil {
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
