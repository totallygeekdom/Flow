import SwiftUI
import FlowCore

/// The video page: player on top, then title, channel and description.
/// In theater mode only the player is shown, filling the window.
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
    /// How deep this page sits in the navigation stack, to tell when it's been popped.
    @State private var pageDepth = Int.max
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
                player
            } else {
                // Wide windows put "Up next" beside the video, like YouTube on desktop;
                // narrow ones put it underneath, like Flow on Android.
                GeometryReader { geometry in
                    let wide = geometry.size.width > 1100
                    ScrollView {
                        HStack(alignment: .top, spacing: 20) {
                            VStack(alignment: .leading, spacing: 12) {
                                player
                                    .aspectRatio(16 / 9, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                details
                                if !wide {
                                    QueueCard()
                                    upNext
                                }
                                CommentsSection(videoId: video.id, token: commentsToken)
                            }
                            if wide {
                                VStack(spacing: 12) {
                                    QueueCard()
                                    upNext
                                }
                                .frame(width: 380)
                            }
                        }
                        .padding()
                    }
                }
            }
        }
        .navigationTitle(shown.title)
        // `.task(id:)` runs when the view appears and again if the id changes.
        .task(id: video.id) {
            await playerController.play(video)
        }
        .task(id: "\(video.id)\(showVoteCounts)") {
            votes = nil
            if showVoteCounts { votes = await ReturnYouTubeDislike.votes(for: video.id) }
        }
        .onAppear {
            playerController.isOnVideoPage = true
            pageDepth = appState.path.count
        }
        // `onDisappear` only fires once the pop animation has finished, which left the mini
        // player missing for a moment after leaving. Notice the pop as soon as it starts.
        .onChange(of: appState.path.count) { _, count in
            if count < pageDepth { playerController.isOnVideoPage = false }
        }
        .onDisappear {
            appState.isTheaterMode = false
            // Keeps playing in the mini player.
            playerController.isOnVideoPage = false
        }
    }

    private var player: some View {
        ZStack {
            PlayerSurface(playerController: playerController)
            PlayerOverlay(title: shown.title)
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
    private var details: some View {
        Text(shown.title)
            .font(.title2.bold())
            .textSelection(.enabled)

        HStack {
            if let channelId = shown.channelId {
                VideoChannelAvatar(video: shown, size: 36)
                NavigationLink(value: Channel(id: channelId, name: shown.channelName)) {
                    Text(shown.channelName).font(.headline)
                }
                .buttonStyle(.plain)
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

        if playerController.info?.video.id == video.id, !playerController.chapters.isEmpty {
            ChaptersStrip()
        }

        if playerController.info?.video.id == video.id,
           let description = playerController.info?.description, !description.isEmpty {
            LinkedText(text: description)
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    @ViewBuilder
    private var downloadButton: some View {
        if downloads.isDownloaded(shown.id) {
            Label("Downloaded", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
                .help("Downloaded")
        } else if case .downloading(let fraction)? = downloads.states[shown.id] {
            Label("\(Int(fraction * 100))%", systemImage: "arrow.down.circle")
                .help("Downloading, \(Int(fraction * 100))%")
        } else if downloads.states[shown.id] != nil {
            ProgressView().controlSize(.small)
        } else {
            Button { downloads.start(shown) } label: { Label("Download", systemImage: "arrow.down.circle") }
                .help("Save this video to your Downloads folder")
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

    /// Like, Dislike, Watch Later and Share. Likes stay on this Mac and teach FlowNeuro.
    private var actions: some View {
        HStack(spacing: 8) {
            likeDislike

            Button {
                library.toggleWatchLater(shown)
            } label: {
                Label("Watch Later", systemImage: library.isInWatchLater(shown) ? "clock.fill" : "clock")
            }
            .help(library.isInWatchLater(shown) ? "Remove from Watch Later" : "Save to Watch Later")

            downloadButton

            AddToPlaylistMenu(video: shown, label: Label("Add to Playlist", systemImage: "text.badge.plus"))
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Add to Playlist")

            ShareLink(item: URL(string: "https://youtu.be/\(video.id)")!) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .help("Share")
        }
        .labelStyle(.iconOnly)
        .controlSize(.large)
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

/// The video's chapters in a sideways row. Click one to jump there; the one playing is outlined.
private struct ChaptersStrip: View {
    @Environment(PlayerController.self) private var playerController

    var body: some View {
        let current = playerController.currentChapter
        VStack(alignment: .leading, spacing: 8) {
            Text("Chapters").font(.headline)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(playerController.chapters) { chapter in
                            Button {
                                playerController.seek(to: chapter.start)
                            } label: {
                                ChapterCard(chapter: chapter, isCurrent: chapter == current)
                            }
                            .buttonStyle(.plain)
                            .id(chapter.id)
                        }
                    }
                }
                // Keep the playing chapter in view as the video moves on.
                .onChange(of: current) { _, chapter in
                    guard let chapter else { return }
                    withAnimation { proxy.scrollTo(chapter.id, anchor: .center) }
                }
            }
        }
    }
}

private struct ChapterCard: View {
    let chapter: Chapter
    let isCurrent: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            AsyncImage(url: chapter.thumbnailURL) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Rectangle().fill(.quaternary)
            }
            .frame(width: 160, height: 90)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: isCurrent ? 3 : 0)
            }
            Text(Video.format(seconds: chapter.start) ?? "0:00")
                .font(.caption.monospacedDigit())
                .foregroundStyle(isCurrent ? Color.accentColor : .secondary)
            Text(chapter.title)
                .font(.callout)
                .lineLimit(2)
                .frame(width: 160, alignment: .leading)
        }
        .contentShape(Rectangle())
    }
}
