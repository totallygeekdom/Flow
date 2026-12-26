import SwiftUI
import FlowCore

/// A responsive grid of video cards. Columns adapt to the window width.
struct VideoGrid: View {
    let videos: [Video]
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
                VideoGridCell(video: video, badge: badges[video.id])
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
    /// A line under the title saying why the video is here.
    var reason: String?
    /// Home's list layout: a row instead of a card.
    var asRow = false
    var badge: String?

    @Environment(PlayerController.self) private var playerController
    /// Only Home previews videos on their cards.
    @Environment(HomePreviewModel.self) private var preview: HomePreviewModel?
    @Environment(LibraryModel.self) private var library
    @State private var previewTouches = 0

    var body: some View {
        VStack(spacing: 6) {
            // As on Android, a list row has no rating buttons, only the watched mark at its end.
            HStack(alignment: .top) {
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
                if asRow { RowWatchedButton(video: video) }
            }
            if !asRow { CardFeedback(video: video) }
        }
        .contextMenu { VideoMenuItems(video: video) }
    }
}

/// Android's buttons on a card, both off by default: "I want more like this" and "Not
/// interested", and a watched mark that can't be undone from here.
private struct CardFeedback: View {
    /// One height for all three, or the eye, having no text, comes out shorter.
    static let labelHeight: CGFloat = 16
    let video: Video
    @Environment(LibraryModel.self) private var library
    @AppStorage("videoCardActionsEnabled") private var showRating = false
    @AppStorage("videoCardMarkWatchedEnabled") private var showWatched = false

    var body: some View {
        if showRating || showWatched {
            HStack(spacing: 4) {
                if showRating {
                    Button { library.menuInterested(video) } label: {
                        Label("I want more like this", systemImage: "hand.thumbsup")
                            .frame(maxWidth: .infinity, minHeight: CardFeedback.labelHeight)
                    }
                    Button { library.menuNotInterested(video) } label: {
                        Label("Not interested", systemImage: "hand.thumbsdown")
                            .frame(maxWidth: .infinity, minHeight: CardFeedback.labelHeight)
                    }
                }
                if showWatched { WatchedButton(video: video, labelHeight: CardFeedback.labelHeight) }
            }
            .buttonStyle(CardButtonStyle())
            .lineLimit(1)
            .clickable()
        }
    }
}

/// A flat capsule for the buttons on a card. Not glass: every card has its own buttons, and a
/// scrolling grid of glass is slow to draw. Glass stays for toolbars, bars and panels.
private struct CardButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.primary.opacity(configuration.isPressed ? 0.18 : 0.08), in: Capsule())
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Capsule())
    }
}

/// Android's eye: marks a video watched. It can't be undone from here.
private struct WatchedButton: View {
    let video: Video
    var labelHeight: CGFloat?
    @Environment(LibraryModel.self) private var library

    var body: some View {
        let watched = library.data.isWatched(video.id)
        Button { library.menuSetWatched(true, video: video) } label: {
            Image(systemName: watched ? "eye.fill" : "eye")
                .frame(minHeight: labelHeight)
        }
        .disabled(watched)
        .tooltip("Mark watched")
    }
}

/// The eye at the end of a list row, when Settings turns it on.
private struct RowWatchedButton: View {
    let video: Video
    @AppStorage("videoCardMarkWatchedEnabled") private var showWatched = false

    var body: some View {
        if showWatched {
            WatchedButton(video: video)
                .buttonStyle(.borderless)
                .clickable()
                .padding(.top, 8)
        }
    }
}

/// One video in a grid: big thumbnail with duration, then title and channel.
struct VideoCard: View {
    @Environment(LibraryModel.self) private var library
    let video: Video
    var badge: String?
    var reason: String?
    /// Settings > Integrations > DeArrow, with Android's defaults.
    @AppStorage("dearrowEnabled") private var dearrowEnabled = false
    @AppStorage("dearrowRandomFrame") private var dearrowRandomFrame = true
    @AppStorage("dearrowThumbnailsOnly") private var dearrowThumbnailsOnly = false
    @AppStorage("dearrowBadge") private var dearrowBadge = false
    /// Watched so a change of date setting redraws the card.
    @AppStorage("dateDisplayMode") private var dateMode = "RELATIVE"
    @AppStorage("dateFormatStyle") private var dateFormat = "SYSTEM"
    @AppStorage("dateModeLists") private var listsDateMode = "DEFAULT"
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
        let _ = (dateMode, dateFormat, listsDateMode)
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
                .thumbnailShape()
                .overlay(alignment: .topTrailing) {
                    if badged, !isPreviewing {
                        Image(systemName: "wand.and.stars")
                            .thumbnailBadge()
                            .help("Changed by DeArrow")
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let duration = badge ?? video.formattedDuration, !isPreviewing {
                        Text(duration)
                            .thumbnailBadge()
                    }
                }

            HStack(alignment: .top, spacing: 10) {
                VideoChannelAvatar(video: video, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    VideoTitle(videoId: video.id, fallback: deArrow?.title ?? video.title, allowsOriginal: deArrow?.title == nil)
                        .font(.headline)
                        // Both lines are always held, so every card in a row is the same height.
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    // A warning about the channel matters more than why the feed picked the video.
                    // Its line is held on cards with nothing to say, for the same reason.
                    let note = library.aiList.warns(video.channelId) ? "Suspected AI" : reason
                    Text(note ?? " ").font(.caption).foregroundStyle(.tertiary).lineLimit(1)
                        .accessibilityHidden(note == nil)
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
        if let published = video.dateText(.lists) { parts.append(published) }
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
