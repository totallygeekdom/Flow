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
    /// The chapter list is open: in the side column when the window is wide, else over the page.
    @State private var showsSideChapters = false
    @State private var showsRowChapters = false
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
                player(openChapters: nil)
            } else {
                // Wide windows put "Up next" beside the video, like YouTube on desktop;
                // narrow ones put it underneath, like Flow on Android.
                GeometryReader { geometry in
                    let wide = geometry.size.width > 1100
                    let openChapters: (() -> Void)? = wide ? { showsSideChapters = true } : nil
                    ScrollView {
                        HStack(alignment: .top, spacing: 20) {
                            VStack(alignment: .leading, spacing: 12) {
                                player(openChapters: openChapters)
                                    .aspectRatio(16 / 9, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                details(openChapters: openChapters)
                                if !wide {
                                    QueueCard()
                                    upNext
                                }
                                CommentsSection(videoId: video.id, token: commentsToken)
                            }
                            if wide {
                                // An opened panel takes over the column, as on Android tablets.
                                if showsSideChapters && hasChapters {
                                    ChaptersPanel { showsSideChapters = false }
                                        .frame(width: 380, height: max(geometry.size.height - 32, 300))
                                        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))
                                } else {
                                    VStack(spacing: 12) {
                                        QueueCard()
                                        upNext
                                    }
                                    .frame(width: 380)
                                }
                            }
                        }
                        .padding()
                    }
                }
            }
        }
        .pageSelection()
        .navigationTitle(shown.title)
        // `.task(id:)` runs when the view appears and again if the id changes.
        .onChange(of: video.id) {
            showsSideChapters = false
            showsRowChapters = false
        }
        .task(id: video.id) {
            await playerController.play(video)
        }
        .task(id: "\(video.id)\(showVoteCounts)") {
            votes = nil
            if showVoteCounts { votes = await ReturnYouTubeDislike.votes(for: video.id) }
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

    private func player(openChapters: (() -> Void)?) -> some View {
        ZStack {
            PlayerSurface(playerController: playerController)
            PlayerOverlay(title: shown.title, openChapters: openChapters)
            if playerController.isLoading {
                ProgressView().controlSize(.large)
            } else if let message = playerController.errorMessage {
                ContentUnavailableView("Can't Play This Video", systemImage: "exclamationmark.triangle", description: Text(message))
                    .foregroundStyle(.white)
            }
        }
        .background(.black)
    }

    @ViewBuilder
    private func details(openChapters: (() -> Void)?) -> some View {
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

        if hasChapters {
            ChaptersRow(count: playerController.chapters.count) {
                if let openChapters { openChapters() } else { showsRowChapters = true }
            }
            .popover(isPresented: $showsRowChapters) {
                ChaptersPanel { showsRowChapters = false }
                    .frame(width: 360, height: 420)
            }
        }

        if playerController.info?.video.id == video.id,
           let description = playerController.info?.description, !description.isEmpty {
            LinkedText(text: description)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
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
        .clickable()
    }

    @ViewBuilder
    private var upNext: some View {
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
