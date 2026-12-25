import FlowCore
import SwiftUI

extension EnvironmentValues {
    /// Set where the menu is outside the window's pages (the notifications popover), so
    /// "Go to Channel" can't be a link there.
    @Entry var openChannel: ((Channel) -> Void)?
}

/// A video's right-click menu: Android's quick actions sheet (`VideoQuickActionsSheet`), in its
/// order and groups. A list that can do more with the video (move it, remove it) adds its rows last.
struct VideoMenuItems<Extra: View>: View {
    let video: Video
    let extra: Extra

    @Environment(DownloadManager.self) private var downloads
    @Environment(LibraryModel.self) private var library
    @Environment(\.openChannel) private var openChannel
    /// Settings > Integrations > Report from the video menu (Android's default: off).
    @AppStorage("aiListReportEnabled") private var reportsAI = false
    @AppStorage("notesEnabled") private var personalNotes = true
    @AppStorage("channelNotesEnabled") private var channelNotes = true

    init(video: Video, @ViewBuilder extra: () -> Extra) {
        self.video = video
        self.extra = extra()
    }

    /// A file on this Mac has no channel, page or download.
    private var isLocal: Bool { LocalMedia.isLocal(video.id) }

    var body: some View {
        Menu("Save to Playlist", systemImage: "text.badge.plus") { SaveMenuItems(video: video) }
        Toggle(isOn: Binding(get: { library.isInWatchLater(video) }, set: { _ in library.menuToggleWatchLater(video) })) {
            Label("Watch Later", systemImage: "clock")
        }
        if !isLocal {
            if downloads.isDownloaded(video.id) {
                Button("Downloaded", systemImage: "checkmark.circle") {}.disabled(true)
            } else {
                Button("Download", systemImage: "arrow.down.circle") { downloads.start(video) }
            }
        }
        if !video.isShort {
            Section("Playback") { QueueMenuItems(video: video) }
        }
        if let channelId = video.channelId, !isLocal {
            channelSection(Channel(id: channelId, name: video.channelName))
        }
        Section("Recommendations") {
            if !isLocal {
                Button("I Want More Like This", systemImage: "hand.thumbsup") { library.menuInterested(video) }
                Button("Not Interested", systemImage: "hand.thumbsdown") { library.menuNotInterested(video) }
                Button("Mark as Repetitive", systemImage: "clock.arrow.2.circlepath") { library.menuRepetitive(video) }
            }
            let watched = library.data.isWatched(video.id)
            Button(watched ? "Mark as Unwatched" : "Mark as Watched", systemImage: watched ? "eye.slash" : "eye") {
                library.menuSetWatched(!watched, video: video)
            }
            if let channelId = video.channelId, !isLocal {
                if isCollaboration {
                    Button("Don't Show This Channel…", systemImage: "nosign", role: .destructive) {
                        library.collaboratorRequest = CollaboratorRequest(video: video, hides: true)
                    }
                } else {
                    Button("Don't Show This Channel", systemImage: "nosign", role: .destructive) {
                        library.menuBlockChannel(Channel(id: channelId, name: video.channelName))
                    }
                }
                if reportsAI {
                    Button("Report AI Channel…", systemImage: "flag") { library.aiReportVideo = video }
                }
            }
        }
        Section {
            if !isLocal, let link = URL(string: "https://www.youtube.com/watch?v=\(video.id)") {
                ShareLink(item: VideoShare.text(for: video, link: link)) {
                    Label("Share…", systemImage: "square.and.arrow.up")
                }
                Button("Copy Video Link", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(link.absoluteString, forType: .string)
                }
                Button("Details", systemImage: "info.circle") { library.detailsVideo = video }
            }
            extra
        }
    }

    /// A byline that reads like several channels, Android's cue to ask which.
    private var isCollaboration: Bool { SharedAiReport.looksLikeCollaboration(video.channelName) }

    @ViewBuilder
    private func channelSection(_ channel: Channel) -> some View {
        Section("Channel") {
            if isCollaboration {
                Button("Collaborators…", systemImage: "person.2") {
                    library.collaboratorRequest = CollaboratorRequest(video: video, hides: false)
                }
            } else {
                singleChannelRows(channel)
            }
        }
    }

    @ViewBuilder
    private func singleChannelRows(_ channel: Channel) -> some View {
        if let openChannel {
            Button("Go to Channel", systemImage: "person.crop.circle") { openChannel(channel) }
        } else {
            NavigationLink(value: channel) { Label("Go to Channel", systemImage: "person.crop.circle") }
        }
        let subscribed = library.isSubscribed(channel.id)
        Button(subscribed ? "Unsubscribe" : "Subscribe",
               systemImage: subscribed ? "person.badge.minus" : "person.badge.plus") {
            library.menuToggleSubscription(channel)
        }
        if subscribed {
            // Android's channel row has the bell, note and group entries of its subscribe button.
            ChannelAlertItems(channelId: channel.id)
            if personalNotes && channelNotes {
                Button(library.data.channelNotes[channel.id] == nil ? "Add Note" : "Edit Note",
                       systemImage: "note.text") { library.noteChannel = channel }
            }
            ChannelGroupMenu(channelId: channel.id) { library.newGroupChannel = channel.id }
            let hidden = library.data.hidesShorts(from: channel.id)
            Button(hidden ? "Show Shorts from This Channel" : "Hide Shorts from This Channel") {
                library.setShortsHidden(!hidden, for: channel)
            }
        }
    }
}

extension VideoMenuItems where Extra == EmptyView {
    init(video: Video) {
        self.init(video: video) { EmptyView() }
    }
}

/// What Share sends: Android's message with the link, or the link alone with "Share links without text".
enum VideoShare {
    static func text(for video: Video, link: URL) -> String {
        if UserDefaults.standard.bool(forKey: "shareWithoutText") { return link.absoluteString }
        return "Check out this video: \(video.title)\n\(link.absoluteString)"
    }
}
