import SwiftUI
import FlowCore

/// The video page, laid out like YouTube's website: the player, title, channel, buttons,
/// description and comments in a wide column, and the queue, chapters and related videos beside
/// it. A narrow window has one column. Theater mode gives the player the window's width; in full
/// screen it is all there is.
struct VideoDetailView: View {
    let video: Video
    @Environment(PlayerController.self) private var playerController
    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(DownloadManager.self) private var downloads
    @AppStorage("showRelatedVideos") private var showRelated = true
    /// Android's "Return YouTube Dislike" setting (on by default).
    @AppStorage("returnYouTubeDislike") private var showVoteCounts = true
    @State private var votes: ReturnYouTubeDislike.Votes?
    /// Android's "Comments" and "Comments preview" settings (both on by default).
    @AppStorage("commentsEnabled") private var commentsEnabled = true
    @AppStorage("commentsPreviewEnabled") private var commentsPreview = true
    // Android's "Ambient glow" and "Ambient mode", both off by default.
    @AppStorage("videoAmbientGlowEnabled") private var ambientGlow = false
    @AppStorage("videoAmbientModeEnabled") private var ambientMode = false
    @State private var showsChapters = false
    @State private var descriptionOpen = false
    /// The one-column page folds comments to their latest one until you open them.
    @State private var commentsOpen = false
    @State private var isFullScreen = false
    /// Whether the page is wide enough for a side column, where the download choices go.
    @State private var hasRoomBeside = false
    @State private var comments = CommentsStore()
    /// How deep this page sits in the navigation stack, to tell when it's been popped.
    @State private var pageDepth = Int.max
    @State private var pageID = UUID()
    /// Up next loads with the video, so it only shows once this page's video is playing.
    private var related: [Video] {
        showRelated && playerController.info?.video.id == video.id ? library.visible(playerController.related) : []
    }
    private var commentsToken: String? {
        playerController.info?.video.id == video.id ? playerController.commentsToken : nil
    }

    /// Prefer the full details from the player response once they've loaded.
    private var shown: Video {
        playerController.info?.video.id == video.id ? playerController.info!.video : video
    }

    var body: some View {
        GeometryReader { geometry in
            Group {
                if appState.isTheaterMode, isFullScreen {
                    player(openChapters: nil, openComments: nil)
                } else {
                    page(size: geometry.size)
                }
            }
            .onChange(of: geometry.size.width >= 840 && !(appState.isTheaterMode && isFullScreen), initial: true) { _, room in
                hasRoomBeside = room
                hostDownloads()
            }
        }
        // One panel at a time: the download choices and the chapter list take turns.
        .onChange(of: downloadOpen) { _, open in
            if open { showsChapters = false }
        }
        .onChange(of: showsChapters) { _, open in
            if open, downloadOpen { downloads.sheetVideo = nil }
        }
        .pageSelection()
        .navigationTitle(shown.title)
        // `.task(id:)` runs when the view appears and again if the id changes.
        .onChange(of: video.id) { old, _ in
            if downloads.sheetVideo?.id == old { downloads.sheetVideo = nil }
            hostDownloads()
            showsChapters = false
            descriptionOpen = false
            commentsOpen = false
        }
        .onAppear { isFullScreen = NSApp.keyWindow?.styleMask.contains(.fullScreen) == true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { _ in
            isFullScreen = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { _ in
            isFullScreen = false
        }
        .task(id: commentsEnabled ? commentsToken : nil) {
            await comments.start(commentsEnabled ? commentsToken : nil)
        }
        // "Open videos in fullscreen".
        .onChange(of: playerController.fullscreenRequests, initial: false) {
            appState.isTheaterMode = true
            if let window = NSApp.keyWindow, !window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
        }
        .task(id: video.id) {
            await playerController.play(video)
        }
        .task(id: "\(video.id)\(showVoteCounts)") {
            votes = nil
            if showVoteCounts, !LocalMedia.isLocal(video.id) { votes = await ReturnYouTubeDislike.votes(for: video.id) }
        }
        .onAppear {
            playerController.setPage(pageID, visible: true)
            pageDepth = appState.path.count
            hostDownloads()
        }
        // `onDisappear` only fires once the pop animation has finished, which left the mini
        // player missing for a moment after leaving. Notice the pop as soon as it starts.
        .onChange(of: appState.path.count) { _, count in
            if count < pageDepth { playerController.setPage(pageID, visible: false) }
            // Covered or popped, the panel closes rather than turning into a sheet.
            if count == pageDepth { hostDownloads() } else { leaveDownloads() }
        }
        .onDisappear {
            appState.isTheaterMode = false
            leaveDownloads()
            // Keeps playing in the mini player.
            playerController.setPage(pageID, visible: false)
        }
    }

    private var downloadOpen: Bool {
        downloads.panelHost == video.id && downloads.sheetVideo?.id == video.id
    }

    /// Takes the download choices for this video while there's a column to put them in. A
    /// window made narrow gets the sheet back.
    private func hostDownloads() {
        if hasRoomBeside {
            downloads.panelHost = video.id
        } else if downloads.panelHost == video.id {
            downloads.panelHost = nil
        }
    }

    private func leaveDownloads() {
        guard downloads.panelHost == video.id else { return }
        if downloads.sheetVideo?.id == video.id { downloads.sheetVideo = nil }
        downloads.panelHost = nil
    }

    /// The chapters belong to this page's video once it's the one loaded.
    private var hasChapters: Bool {
        playerController.info?.video.id == video.id && !playerController.chapters.isEmpty
    }

    private var showsComments: Bool {
        commentsEnabled && commentsToken != nil && playerController.info?.isLive != true
    }

    /// One scrolling page, as on the website.
    private func page(size: CGSize) -> some View {
        let wide = size.width >= 840
        let theater = appState.isTheaterMode
        let chaptersOpen = showsChapters && hasChapters
        let hasSide = wide && (showRelated || playerController.queue.isVisible || chaptersOpen || downloadOpen)
        let sideWidth = min(max(size.width * 0.3, 320), 420)
        let mainWidth = size.width - 40 - (hasSide ? sideWidth + 20 : 0)
        // The player fills its column, but leaves the title in view.
        let height = max(min((theater ? size.width : mainWidth) * 9 / 16, size.height - (theater ? 110 : 150)), 180)

        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    if theater {
                        watchPlayer(proxy: proxy, folds: !wide).frame(height: height)
                    }
                    HStack(alignment: .top, spacing: 20) {
                        mainColumn(proxy: proxy, wide: wide, width: size.width, mainWidth: mainWidth,
                                   playerHeight: theater ? nil : height)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if hasSide {
                            // As on the website, the queue and chapter list are about as tall as the video.
                            let panel = max(min(mainWidth * 9 / 16, size.height - 150), 400)
                            VStack(spacing: 12) { sideContent(asGrid: false, panelHeight: panel) }
                                .frame(width: sideWidth)
                        }
                    }
                    .padding(20)
                }
            }
        }
    }

    /// Under (or, outside theater mode, including) the player. [playerHeight] is nil in theater
    /// mode, where the player is above both columns.
    private func mainColumn(proxy: ScrollViewProxy, wide: Bool, width: CGFloat, mainWidth: CGFloat,
                            playerHeight: CGFloat?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let playerHeight {
                watchPlayer(proxy: proxy, folds: !wide)
                    .frame(height: playerHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .background {
                        if ambientGlow {
                            AmbientPicture().scaleEffect(1.06).opacity(0.7)
                        }
                    }
            }
            titleAndActions(width: mainWidth)
            descriptionBox
            if !wide {
                sideContent(asGrid: width >= 600, panelHeight: nil)
            }
            if showsComments {
                Group {
                    if !wide, commentsPreview, !commentsOpen {
                        commentsTeaser
                    } else {
                        commentsSection
                    }
                }
                .id("comments")
            }
        }
    }

    private func watchPlayer(proxy: ScrollViewProxy, folds: Bool) -> some View {
        player(
            openChapters: {
                showsChapters = true
                // In one column the list is further down the page.
                if folds { Task { withAnimation { proxy.scrollTo("chapters") } } }
            },
            openComments: showsComments ? {
                commentsOpen = true
                withAnimation { proxy.scrollTo("comments", anchor: .top) }
            } : nil
        )
    }

    private func player(openChapters: (() -> Void)?, openComments: (() -> Void)?) -> some View {
        ZStack {
            if ambientMode {
                AmbientPicture().clipped()
            }
            PlayerSurface(playerController: playerController, clearBackground: ambientMode)
            PlayerOverlay(title: shown.title, openChapters: openChapters, openComments: openComments)
            if playerController.isLoading {
                ProgressView().controlSize(.large)
            } else if let message = playerController.errorMessage {
                ContentUnavailableView("Can't Play This Video", systemImage: "exclamationmark.triangle", description: Text(message))
                    .foregroundStyle(.white)
            }
        }
        .background(.black)
    }

    /// The queue, then chapters when open, then related videos. The download choices, when
    /// open, stand in for the queue.
    @ViewBuilder
    private func sideContent(asGrid: Bool, panelHeight: CGFloat?) -> some View {
        if downloadOpen {
            DownloadSheet(video: shown) { downloads.sheetVideo = nil }
                .frame(height: max(panelHeight ?? 0, 480))
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                .id(video.id)
        } else {
            QueueColumn(height: panelHeight ?? 400)
        }
        if showsChapters, hasChapters {
            ChaptersPanel { showsChapters = false }
                .frame(height: panelHeight ?? 440)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
                .id("chapters")
        }
        upNext(asGrid: asGrid)
    }

    private var descriptionText: String? {
        guard playerController.info?.video.id == video.id,
              let text = playerController.info?.description, !text.isEmpty else { return nil }
        return text
    }

    /// "1,234 views · 2 days ago", with whichever parts are known.
    private var facts: String? {
        let parts = [shown.viewCount.map { "\($0.formatted()) views" }, shown.publishedText].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The title, then the channel on the left and the buttons on the right.
    @ViewBuilder
    private func titleAndActions(width: CGFloat) -> some View {
        Text(shown.title)
            .font(.title2.bold())
            .selectableText()
        if width >= 640 {
            HStack(spacing: 16) {
                channelRow
                actions.frame(maxWidth: .infinity, alignment: .trailing)
            }
        } else {
            channelRow
            actions.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var channelRow: some View {
        HStack(spacing: 10) {
            if let channelId = shown.channelId {
                let channel = Channel(id: channelId, name: shown.channelName)
                VideoChannelAvatar(video: shown, size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    NavigationLink(value: channel) {
                        Text(shown.channelName).font(.headline).lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .clickable()
                    if playerController.info?.video.id == video.id, let subscribers = playerController.subscriberText {
                        Text(subscribers).font(.caption).foregroundStyle(.secondary)
                    }
                }
                SubscribeButton(channel: channel)
                    .padding(.leading, 6)
            } else {
                Text(shown.channelName).font(.headline)
            }
        }
    }

    /// Views and date, then the description, which opens where it is. Chapters sit inside it.
    private var descriptionBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let facts {
                Text(facts).font(.headline)
            }
            LinkedText(text: descriptionText ?? "No description.")
                .lineLimit(descriptionOpen ? nil : 3)
                .fixedSize(horizontal: false, vertical: true)
            if descriptionOpen, hasChapters {
                chapterStrip
            }
            if descriptionText != nil || hasChapters {
                Button(descriptionOpen ? "Show less" : "...more") { descriptionOpen.toggle() }
                    .buttonStyle(.plain)
                    .fontWeight(.semibold)
                    .clickable()
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }

    private var chapterStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Chapters").font(.headline)
                Spacer()
                Button("View all") { showsChapters = true }
                    .buttonStyle(.link)
                    .clickable()
            }
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 10) {
                    ForEach(playerController.chapters) { chapter in
                        Button { playerController.seek(to: chapter.start) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                AsyncImage(url: chapter.thumbnailURL ?? shown.thumbnailURL) { image in
                                    image.resizable().aspectRatio(contentMode: .fill)
                                } placeholder: {
                                    Rectangle().fill(.quaternary)
                                }
                                .frame(width: 144, height: 81)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                Text(chapter.title).font(.callout).lineLimit(2)
                                Text(Video.format(seconds: chapter.start) ?? "0:00")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .frame(width: 144, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .clickable()
                    }
                }
            }
        }
    }

    /// One column's folded comments: the count and the latest one.
    private var commentsTeaser: some View {
        Button { commentsOpen = true } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(comments.countText ?? "Comments").font(.headline)
                    Spacer()
                    Image(systemName: "chevron.down")
                }
                if let latest = comments.comments.first {
                    Text("\(latest.author): \(latest.text)").lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
        .help("Show comments")
    }

    private var commentsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 20) {
                Text(comments.countText ?? "Comments").font(.title3.bold())
                if comments.sorts.count > 1 {
                    Menu {
                        ForEach(Array(comments.sorts.enumerated()), id: \.offset) { index, sort in
                            Toggle(sort.title, isOn: Binding(
                                get: { comments.sortIndex == index },
                                set: { _ in Task { await comments.choose(index) } }
                            ))
                        }
                    } label: {
                        Label("Sort by", systemImage: "line.3.horizontal.decrease")
                    }
                    .fixedSize()
                    .help("Sort comments")
                    .clickable()
                }
            }
            CommentsList(store: comments)
        }
        .padding(.top, 8)
    }

    /// Android's segmented Like | Dislike: the like side shows the count (or "Like"/"Liked"),
    /// the dislike side shows a count only when there is one.
    private var likeDislike: some View {
        let liked = library.isLiked(shown)
        let disliked = library.isDisliked(shown)
        // YouTube's own count always shows; Return YouTube Dislike only fills in when there is none.
        let watchPageLikes = playerController.info?.video.id == shown.id ? playerController.likeCount ?? 0 : 0
        let likes = watchPageLikes > 0 ? watchPageLikes : (showVoteCounts ? votes?.likes ?? 0 : 0)
        let dislikes = showVoteCounts ? votes?.dislikes ?? 0 : 0
        return ControlGroup {
            Button {
                library.toggleLike(shown, description: playerController.info?.description)
            } label: {
                Label(likes > 0 ? compact(likes) : (liked ? "Liked" : "Like"),
                      systemImage: liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .labelStyle(.titleAndIcon)
            }
            .help(liked ? "Remove Like" : "Like")
            Button {
                library.toggleDislike(shown, description: playerController.info?.description)
            } label: {
                if dislikes > 0 {
                    Label(compact(dislikes), systemImage: disliked ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                        .labelStyle(.titleAndIcon)
                } else {
                    Label("Dislike", systemImage: disliked ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                        .labelStyle(.iconOnly)
                }
            }
            .help(disliked ? "Remove Dislike" : "Dislike")
        }
        .fixedSize()
    }

    private func compact(_ count: Int) -> String { count.formatted(.number.notation(.compactName)) }

    private var actions: some View {
        WatchActionRow(
            video: shown,
            isLive: playerController.info?.video.id == shown.id && playerController.info?.isLive == true,
            likeDislike: likeDislike
        )
    }

    @ViewBuilder
    private func upNext(asGrid: Bool) -> some View {
        if !related.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Up next").font(.title3.bold())
                    Spacer()
                    Toggle("Autoplay", isOn: Binding(
                        get: { playerController.autoplay },
                        set: { playerController.autoplay = $0 }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .disabled(playerController.isLooping)
                }
                if asGrid {
                    VideoGrid(videos: related, isInset: false)
                } else {
                    ForEach(related) { video in
                        NavigationLink(value: video) { VideoRow(video: video) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                QueueMenuItems(video: video)
                                AddToPlaylistMenu(video: video)
                            }
                    }
                }
            }
        }
    }
}
