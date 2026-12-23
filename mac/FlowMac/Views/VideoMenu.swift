import FlowCore
import SwiftUI

/// A video's right-click menu: Android's quick actions sheet (`VideoQuickActionsSheet`), in its
/// order and groups. A list that can do more with the video (move it, remove it) adds its rows last.
struct VideoMenuItems<Extra: View>: View {
    let video: Video
    let extra: Extra

    @Environment(DownloadManager.self) private var downloads
    @Environment(LibraryModel.self) private var library

    init(video: Video, @ViewBuilder extra: () -> Extra) {
        self.video = video
        self.extra = extra()
    }

    /// A file on this Mac has no channel, page or download.
    private var isLocal: Bool { LocalMedia.isLocal(video.id) }

    var body: some View {
        AddToPlaylistMenu(video: video, label: Label("Save", systemImage: "text.badge.plus"))
        Toggle(isOn: Binding(get: { library.isInWatchLater(video) }, set: { _ in library.toggleWatchLater(video) })) {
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
                Button("I Want More Like This", systemImage: "hand.thumbsup") { library.markInterested(video) }
                Button("Not Interested", systemImage: "hand.thumbsdown") { library.notInterested(video) }
                Button("Mark as Repetitive", systemImage: "clock.arrow.2.circlepath") { library.markRepetitive(video) }
            }
            let watched = library.data.isWatched(video.id)
            Button(watched ? "Mark as Unwatched" : "Mark as Watched", systemImage: watched ? "eye.slash" : "eye") {
                library.setWatched(!watched, video: video)
            }
            if let channelId = video.channelId, !isLocal {
                Button("Don't Show This Channel", systemImage: "nosign", role: .destructive) {
                    library.blockChannel(Channel(id: channelId, name: video.channelName))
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

    @ViewBuilder
    private func channelSection(_ channel: Channel) -> some View {
        Section("Channel") {
            NavigationLink(value: channel) { Label("Go to Channel", systemImage: "person.crop.circle") }
            let subscribed = library.isSubscribed(channel.id)
            Button(subscribed ? "Unsubscribe" : "Subscribe",
                   systemImage: subscribed ? "person.badge.minus" : "person.badge.plus") {
                library.toggleSubscription(channel)
            }
            if subscribed {
                let hidden = library.data.hidesShorts(from: channel.id)
                Button(hidden ? "Show Shorts from This Channel" : "Hide Shorts from This Channel") {
                    library.setShortsHidden(!hidden, for: channel)
                }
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
