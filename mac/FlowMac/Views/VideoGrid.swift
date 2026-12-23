import SwiftUI
import FlowCore

/// A responsive grid of video cards. Columns adapt to the window width.
struct VideoGrid: View {
    let videos: [Video]
    var showsNotInterested = false
    /// What a card says on its thumbnail instead of a length ("LIVE", "UPCOMING"), by video id.
    var badges: [String: String] = [:]
    /// Told when a card comes on screen and when it leaves.
    var onVisibility: ((String, Bool) -> Void)?

    /// Off where the page around the grid is already padded.
    var isInset = true

    @AppStorage("homeFeedColumns") private var feedColumns = FeedColumns.auto.rawValue
    @State private var width: CGFloat = 0

    private var columns: [GridItem] {
        let preference = FeedColumns(rawValue: feedColumns) ?? .auto
        // A single card stays the size an automatic column would be, rather than filling the window.
        let widest: CGFloat = preference == .one && width > 0
            ? width / CGFloat(FeedColumns.auto.count(width: width)) : .infinity
        return Array(repeating: GridItem(.flexible(maximum: widest), spacing: 16, alignment: .top),
                     count: preference.count(width: width))
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 20) {
            ForEach(videos) { video in
                VideoGridCell(video: video, showsNotInterested: showsNotInterested, badge: badges[video.id])
                    .onAppear { onVisibility?(video.id, true) }
                    .onDisappear { onVisibility?(video.id, false) }
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .padding(.all, isInset ? nil : 0)
    }
}

/// One video of a grid, with its buttons and right-click menu.
struct VideoGridCell: View {
    let video: Video
    var showsNotInterested = false
    /// A line under the title saying why the video is here.
    var reason: String?
    /// Home's list layout: a row instead of a card.
    var asRow = false
    var badge: String?

    @Environment(PlayerController.self) private var playerController
    /// Only Home previews videos on their cards.
    @Environment(HomePreviewModel.self) private var preview: HomePreviewModel?
    @State private var previewTouches = 0

    var body: some View {
        VStack(spacing: 6) {
            NavigationLink(value: video) {
                if asRow {
                    VideoRow(video: video, badge: badge).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VideoCard(video: video, badge: badge, reason: reason)
                }
            }
            .buttonStyle(.plain)
            .simultaneousGesture(TapGesture().onEnded {
                if let seconds = preview?.openAt(video.id) { playerController.previewHandoff = (video.id, seconds) }
            })
            .overlay(alignment: .top) {
                if let preview, preview.activeID == video.id, preview.showsVideo {
                    // Over the thumbnail only; clicks outside the controls still open the video.
                    Color.clear
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .allowsHitTesting(false)
                        .overlay { HomePreviewControls(preview: preview, touches: previewTouches) }
                }
            }
            .onContinuousHover { _ in
                if preview?.activeID == video.id { previewTouches += 1 }
            }
            CardFeedback(video: video)
        }
        .contextMenu { VideoMenuItems(video: video, showsNotInterested: showsNotInterested) }
    }
}

struct VideoMenuItems: View {
    let video: Video
    var showsNotInterested = false

    @Environment(DownloadManager.self) private var downloads
    @Environment(LibraryModel.self) private var library

    var body: some View {
        QueueMenuItems(video: video)
        if let channelId = video.channelId {
            NavigationLink("Go to Channel", value: Channel(id: channelId, name: video.channelName))
        }
        AddToPlaylistMenu(video: video)
        if !downloads.isDownloaded(video.id) {
            Button("Download") { downloads.start(video) }
        }
        if let channelId = video.channelId {
            Button("Block Channel") { library.blockChannel(Channel(id: channelId, name: video.channelName)) }
        }
        if let channelId = video.channelId, library.isSubscribed(channelId) {
            let channel = Channel(id: channelId, name: video.channelName)
            let hidden = library.data.hidesShorts(from: channelId)
            Button(hidden ? "Show Shorts from This Channel" : "Hide Shorts from This Channel") {
                library.setShortsHidden(!hidden, for: channel)
            }
        }
        if showsNotInterested {
            Button("Not Interested") { library.notInterested(video) }
        }
        Button("Copy Link") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("https://youtu.be/\(video.id)", forType: .string)
        }
    }
}

/// Android's buttons on a card, both off by default: "I want more like this" and "Not
/// interested", and a watched mark that can't be undone from here.
private struct CardFeedback: View {
    let video: Video
    @Environment(LibraryModel.self) private var library
    @AppStorage("videoCardActionsEnabled") private var showRating = false
    @AppStorage("videoCardMarkWatchedEnabled") private var showWatched = false

    var body: some View {
        if showRating || showWatched {
            HStack(spacing: 4) {
                if showRating {
                    Button { library.markInterested(video) } label: {
                        Label("I want more like this", systemImage: "hand.thumbsup").frame(maxWidth: .infinity)
                    }
                    Button { library.notInterested(video) } label: {
                        Label("Not interested", systemImage: "hand.thumbsdown").frame(maxWidth: .infinity)
                    }
                }
                if showWatched {
                    let watched = library.data.isWatched(video.id)
                    Button { library.setWatched(true, video: video) } label: {
                        Image(systemName: watched ? "eye.fill" : "eye")
                    }
                    .disabled(watched)
                    .help("Mark watched")
                }
            }
            .controlSize(.small)
            .lineLimit(1)
            .clickable()
        }
    }
}

/// One video in a grid: big thumbnail with duration, then title and channel.
struct VideoCard: View {
    let video: Video
    var badge: String?
    var reason: String?
    /// Settings > Integrations > DeArrow, with Android's defaults.
    @AppStorage("dearrowEnabled") private var dearrowEnabled = false
    @AppStorage("dearrowRandomFrame") private var dearrowRandomFrame = true
    @AppStorage("dearrowThumbnailsOnly") private var dearrowThumbnailsOnly = false
    @AppStorage("dearrowBadge") private var dearrowBadge = false
    /// DeArrow's answer, and the video and settings it was for.
    @State private var fetched: (key: String, card: DeArrowCard)?
    /// The URL that loaded, to badge a DeArrow frame only once it shows.
    @State private var shownImage: URL?
    @Environment(HomePreviewModel.self) private var preview: HomePreviewModel?

    private var isPreviewing: Bool { preview?.activeID == video.id && preview?.showsVideo == true }

    private var usesDeArrow: Bool { dearrowEnabled && !LocalMedia.isLocal(video.id) }

    private var deArrowKey: String { "\(video.id) \(dearrowEnabled) \(dearrowRandomFrame) \(dearrowThumbnailsOnly)" }

    private var deArrow: DeArrowCard? {
        guard usesDeArrow else { return nil }
        if let fetched, fetched.key == deArrowKey { return fetched.card }
        return SharedExtras.deArrowCard(for: video, randomFrame: dearrowRandomFrame, thumbnailsOnly: dearrowThumbnailsOnly)
    }

    var body: some View {
        let deArrow = deArrow
        let badged = dearrowBadge && (deArrow?.title != nil
            || (deArrow?.isDeArrowImage == true && shownImage == deArrow?.imageURL))
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    CardImage(url: deArrow.map(\.imageURL) ?? video.thumbnailURL,
                              fallback: deArrow?.fallbackURL,
                              loaded: { shownImage = $0 })
                }
                .overlay { PreviewSurface(videoId: video.id) }
                .overlay(alignment: .bottom) { if !isPreviewing { WatchedBar(videoId: video.id) } }
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(alignment: .topTrailing) {
                    if badged, !isPreviewing {
                        Image(systemName: "wand.and.stars")
                            .font(.caption2.weight(.semibold))
                            .padding(4)
                            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(.white)
                            .padding(6)
                            .help("Changed by DeArrow")
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let duration = badge ?? video.formattedDuration, !isPreviewing {
                        Text(duration)
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4))
                            .foregroundStyle(.white)
                            .padding(6)
                    }
                }

            HStack(alignment: .top, spacing: 10) {
                VideoChannelAvatar(video: video, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(deArrow?.title ?? video.title)
                        .font(.headline)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let reason {
                        Text(reason).font(.caption).foregroundStyle(.tertiary).lineLimit(1)
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .clickable()
        .task(id: deArrowKey) {
            let key = deArrowKey
            guard usesDeArrow, self.deArrow?.needsFetch == true else { return }
            guard let card = await SharedExtras.fetchDeArrowCard(
                for: video, randomFrame: dearrowRandomFrame, thumbnailsOnly: dearrowThumbnailsOnly) else { return }
            fetched = (key, card)
        }
    }

    private var subtitle: String {
        var parts = [video.channelName]
        if let views = video.viewCount { parts.append("\(views.formatted(.number.notation(.compactName))) views") }
        if let published = video.publishedText(relative: true) { parts.append(published) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// A card's picture, with the one to try when it doesn't load.
private struct CardImage: View {
    let url: URL?
    let fallback: URL?
    let loaded: (URL?) -> Void

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().aspectRatio(contentMode: .fill)
                    .onAppear { loaded(url) }
            } else if phase.error != nil, let fallback, fallback != url {
                AsyncImage(url: fallback) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    Rectangle().fill(.quaternary)
                }
            } else {
                Rectangle().fill(.quaternary)
            }
        }
    }
}

extension Video {
    /// When it was published: "2 days ago", or "Streamed 2 days ago" for a past live stream.
    func publishedText(relative: Bool) -> String? {
        guard relative, let publishedAt else { return publishedText }
        let ago = publishedAt.formatted(.relative(presentation: .named))
        return publishedText?.hasPrefix("Streamed ") == true ? "Streamed \(ago)" : ago
    }
}
