import SwiftUI
import FlowCore

/// The video page: player on top, then title, channel and description.
/// In theater mode only the player is shown, filling the window.
struct VideoDetailView: View {
    let video: Video
    @Environment(PlayerController.self) private var playerController
    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @AppStorage("showRelatedVideos") private var showRelated = true
    /// Android's "Return YouTube Dislike" setting (on by default).
    @AppStorage("returnYouTubeDislike") private var showVoteCounts = true
    @State private var votes: ReturnYouTubeDislike.Votes?
    /// Android's "Comments" and "Comments preview" settings (both on by default).
    @AppStorage("commentsEnabled") private var commentsEnabled = true
    @AppStorage("commentsPreviewEnabled") private var commentsPreview = true
    /// The panel you opened: in the side column when the window is wide, else over the lower page.
    // Android's "Ambient glow" and "Ambient mode", both off by default.
    @AppStorage("videoAmbientGlowEnabled") private var ambientGlow = false
    @AppStorage("videoAmbientModeEnabled") private var ambientMode = false
    @State private var panel: VideoPanel?
    /// Closing the comments the side column shows by itself leaves the description there.
    @State private var closedComments = false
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
        Group {
            if appState.isTheaterMode {
                player(openChapters: nil, openComments: nil)
            } else {
                GeometryReader { geometry in
                    // Android's tablet layout: from 840 wide in a landscape window, the video and
                    // its details sit beside one side column. Narrower, everything is one column.
                    let wide = geometry.size.width >= 840 && geometry.size.width > geometry.size.height
                    HStack(spacing: 0) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 12) {
                                player(
                                    openChapters: { panel = .chapters },
                                    openComments: isAvailable(.comments) ? { panel = .comments } : nil
                                )
                                    .aspectRatio(16 / 9, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .background {
                                        if ambientGlow {
                                            AmbientPicture().scaleEffect(1.06).opacity(0.7)
                                        }
                                    }
                                details
                                if !wide {
                                    QueueCard()
                                    upNext(asGrid: geometry.size.width >= 600)
                                }
                            }
                            .padding()
                        }
                        if wide {
                            sideColumn
                                .frame(width: 380)
                        }
                    }
                    // Narrow windows have no side column, so a panel rises over the lower page
                    // like Android's bottom sheet, leaving the video in view.
                    .overlay(alignment: .bottom) {
                        if !wide, let panel, isAvailable(panel) {
                            panelView(panel) { self.panel = nil }
                                .frame(height: geometry.size.height * 0.6)
                                .background(.regularMaterial)
                                .overlay(alignment: .top) { Divider() }
                        }
                    }
                }
            }
        }
        .pageSelection()
        .navigationTitle(shown.title)
        // `.task(id:)` runs when the view appears and again if the id changes.
        .onChange(of: video.id) {
            panel = nil
            closedComments = false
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
        }
        // `onDisappear` only fires once the pop animation has finished, which left the mini
        // player missing for a moment after leaving. Notice the pop as soon as it starts.
        .onChange(of: appState.path.count) { _, count in
            if count < pageDepth { playerController.setPage(pageID, visible: false) }
        }
        .onDisappear {
            appState.isTheaterMode = false
            // Keeps playing in the mini player.
            playerController.setPage(pageID, visible: false)
        }
    }

    /// The chapters belong to this page's video once it's the one loaded.
    private var hasChapters: Bool {
        playerController.info?.video.id == video.id && !playerController.chapters.isEmpty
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

    /// The column beside the video. What you opened takes it over; otherwise it shows related
    /// videos, or with those turned off, the comments or the description, as on Android.
    @ViewBuilder
    private var sideColumn: some View {
        if let panel, isAvailable(panel) {
            panelView(panel) { self.panel = nil }
        } else if showRelated {
            ScrollView {
                VStack(spacing: 12) {
                    QueueCard()
                    upNext(asGrid: false)
                }
                .padding(.vertical)
                .padding(.trailing)
            }
        } else {
            let showsComments = commentsEnabled && !closedComments && playerController.info?.isLive != true
            VStack(spacing: 0) {
                QueueCard().padding(.trailing)
                if showsComments {
                    panelView(.comments) { closedComments = true }
                } else {
                    panelView(.description, onClose: nil)
                }
            }
        }
    }

    private func isAvailable(_ panel: VideoPanel) -> Bool {
        switch panel {
        case .comments: commentsEnabled
        case .description: true
        case .chapters: hasChapters
        }
    }

    @ViewBuilder
    private func panelView(_ panel: VideoPanel, onClose: (() -> Void)?) -> some View {
        switch panel {
        case .comments:
            VideoPanelFrame(title: comments.countText ?? "Comments", onClose: onClose) {
                if commentsToken == nil {
                    Text("No comments to show.").foregroundStyle(.secondary)
                } else {
                    CommentsList(store: comments)
                }
            }
        case .description:
            VideoPanelFrame(title: "Description", onClose: onClose) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(shown.title).font(.headline).selectableText()
                    if let facts {
                        Text(facts).font(.caption).foregroundStyle(.secondary)
                    }
                    if hasChapters {
                        ChaptersRow(count: playerController.chapters.count) { self.panel = .chapters }
                    }
                    LinkedText(text: descriptionText ?? "No description.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .chapters:
            ChaptersPanel { onClose?() }
        }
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

    @ViewBuilder
    private var details: some View {
        Text(shown.title)
            .font(.title2.bold())
            .selectableText()

        HStack {
            if let channelId = shown.channelId {
                VideoChannelAvatar(video: shown, size: 36)
                NavigationLink(value: Channel(id: channelId, name: shown.channelName)) {
                    Text(shown.channelName).font(.headline)
                }
                .buttonStyle(.plain)
                .clickable()
                SubscribeButton(channel: Channel(id: channelId, name: shown.channelName))
                    .controlSize(.small)
            } else {
                Text(shown.channelName).font(.headline)
            }
            if let views = shown.viewCount {
                Text("· \(views.formatted()) views").foregroundStyle(.secondary)
            }
            Spacer()
            actions
        }

        // Short previews, as on Android; each opens in full.
        PreviewCard(title: "Description", subtitle: facts, text: descriptionText, lines: 3) {
            panel = .description
        }
        if commentsEnabled, commentsToken != nil {
            let latest = commentsPreview ? comments.comments.first : nil
            PreviewCard(title: "Comments", subtitle: comments.countText,
                        text: latest.map { "\($0.author): \($0.text)" }, lines: 2) {
                closedComments = false
                panel = .comments
            }
        }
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
