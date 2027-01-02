import AVFoundation
import SwiftUI
import FlowCore
import os

/// The video page, laid out like YouTube's website: the player, title, channel, buttons,
/// description and comments in a wide column, and the queue, chapters and related videos beside
/// it. A narrow window has one column. Theater mode gives the player the window's width; in full
/// screen it is all there is.
struct VideoDetailView: View {
    let video: Video
    @Environment(PlayerController.self) private var playerController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AppState.self) private var appState
    /// In the full screen window this is the video and its panels; the page stays where it was.
    @Environment(\.isPlayerScreen) private var isPlayerScreen
    @Environment(LibraryModel.self) private var library
    @Environment(DownloadManager.self) private var downloads
    @AppStorage("videoAudioQuality") private var audioQuality = "High"
    @AppStorage("showRelatedVideos") private var showRelated = true
    /// Android's "Return YouTube Dislike" setting (on by default).
    @AppStorage("returnYouTubeDislike") private var showVoteCounts = true
    @State private var premiere: Premiere?
    @State private var votes: VoteCounts?
    @AppStorage("dearrowEnabled") private var dearrowEnabled = false
    @State private var deArrowTitle: (id: String, title: String?)?
    /// Android's "Shorts player suggestion", on by default, and what turns it off.
    @AppStorage("shortsPlayerPrompt") private var shortsPrompt = true
    @AppStorage("disableShortsPlayer") private var shortsPlayerDisabled = false
    @State private var suggestsShorts = false
    @State private var suggestedShortsFor: String?
    /// Android's "Original titles".
    @AppStorage("originalTitles") private var originalTitles = false
    @State private var originalTitle: (id: String, title: String?)?
    /// Android's "Comments" and "Comments preview" settings (both on by default).
    @AppStorage("commentsEnabled") private var commentsEnabled = true
    @AppStorage("commentsPreviewEnabled") private var commentsPreview = true
    // Android's "Ambient glow" and "Ambient mode", both off by default.
    @AppStorage("videoAmbientGlowEnabled") private var ambientGlow = false
    @AppStorage("videoAmbientModeEnabled") private var ambientMode = false
    @AppStorage("videoQueueOpen") private var queueOpen = true
    /// Android's "Live chat" setting, on by default.
    @AppStorage("liveChatEnabled") private var liveChatEnabled = true
    @State private var glow = GlowAnchor()
    @State private var chat = LiveChatModel()
    /// The side panel that's open, if any.
    @State private var panel: VideoPanel?
    @State private var descriptionOpen = false
    @State private var pointerOnDescription = false
    /// The one-column page folds comments to their latest one until you open them.
    @State private var commentsOpen = false
    /// Android's fit, fill and zoom for a video that fills the window.
    @State private var resizeMode = 0
    @AppStorage("videoTitleMaxLines") private var titleLines = 1
    @AppStorage("hashtagsAboveTitle") private var hashtagsAboveTitle = true
    @AppStorage("showRelatedCollections") private var showCollections = true
    @AppStorage("shortsContentEnabled") private var shortsEnabled = true
    /// Whether the page is wide enough for a side column, where the download choices go.
    @State private var hasRoomBeside = false
    /// Scrolled away from the top, so the title bar has the page under it.
    @State private var scrolled = false
    /// While the window's edge is dragged, the description, comments and Up next change width
    /// only in steps, as laying their text out at every width can't keep up.
    @State private var resizing = false
    /// One column or two, kept as it was for the length of a drag: swapping them mid-drag
    /// destroys the queue's List during a live resize, which crashes AppKit.
    @State private var heldWide: Bool?
    /// For comparing only (`videoPageResize` = "hold"): the whole page's size, kept for a drag.
    @State private var heldSize: CGSize?
    /// Ends the stepping once a slide that isn't a drag (the sidebar) has settled.
    @State private var settling: Task<Void, Never>?
    @State private var lastSize = SizeBox()
    @State private var comments = CommentsStore()
    @State private var pageID = UUID()
    /// The video this page has taken the player for.
    @State private var claimed: String?
    /// Another tab has taken the player since, so this page waits to be asked.
    private var isAway: Bool { claimed == video.id && playerController.pageOwner != appState.tabID }
    /// Up next loads with the video, so it only shows once this page's video is playing.
    private var related: [Video] {
        showRelated && playerController.info?.video.id == video.id ? library.visible(playerController.related) : []
    }
    private var collaborators: [Collaborator] {
        playerController.info?.video.id == video.id ? playerController.collaborators : []
    }
    private var commentsToken: String? {
        playerController.info?.video.id == video.id ? playerController.commentsToken : nil
    }

    /// Prefer the full details from the player response once they've loaded.
    private var shown: Video {
        playerController.info?.video.id == video.id ? playerController.info!.video : video
    }

    // In two parts: in one chain the compiler gave up on its type.
    var body: some View {
        if isPlayerScreen {
            followingChatWindow(screenBody)
        } else {
            followingChatWindow(suggestingShorts(mainBody))
        }
    }

    /// While the chat is in its own window there's no panel for it here, and no second connection.
    private func followingChatWindow(_ content: some View) -> some View {
        content
            // Every way of asking for the panel brings the window forward instead.
            .onChange(of: panel) { _, wanted in
                guard wanted == .liveChat else {
                    if wanted != nil { ChatWindow.shared.forgetPanel(tab: appState) }
                    return
                }
                guard ChatWindow.shared.isOpen else { return }
                ChatWindow.shared.bringForward()
                panel = nil
            }
            .onChange(of: ChatWindow.shared.isOpen) { _, open in
                if open {
                    if panel == .liveChat { panel = nil }
                } else if isPlayerScreen == appState.videoIsInPlayerScreen, let chatSource,
                          let returned = ChatWindow.shared.reclaim(videoId: video.id, token: chatSource.token) {
                    // The window's messages come back with it.
                    chat.stop()
                    chat = returned
                }
                startChat()
                // Back where it was popped out from, if that page is still as it was.
                if !open, isPlayerScreen == appState.videoIsInPlayerScreen, chatSource != nil, panel == nil,
                   ChatWindow.shared.takePanel(tab: appState, videoId: video.id) {
                    panel = .liveChat
                }
            }
    }

    /// Hands this page's chat, with what it has so far, to a window of its own.
    private func popOutChat() {
        ChatWindow.shared.open(taking: chat)
        ChatWindow.shared.restorePanelLater(tab: appState, videoId: video.id)
        chat = LiveChatModel()
        panel = nil
    }

    /// What the full screen window needs of the page. Playing, downloads and what follows the
    /// video being closed stay with the page, which is still there.
    private var screenBody: some View {
        GeometryReader { geometry in
            // The whole window's, which doesn't change as the toolbar comes and goes.
            fullScreen(height: geometry.size.height + geometry.safeAreaInsets.top
                + geometry.safeAreaInsets.bottom)
        }
        .task(id: "\(video.id) \(playerController.errorMessage ?? "")") {
            premiere = nil
            guard playerController.errorMessage != nil, playerController.requestedID == video.id else { return }
            premiere = await SharedUpcoming.premiere(videoId: video.id)
        }
        .background(PlayerKeys(controller: playerController, appState: appState, videoID: video.id,
                               closePanel: { closeFullScreenPanel() }))
        .onChange(of: displayTitle, initial: true) { appState.videoTitle = displayTitle }
        .onChange(of: chatSource?.token, initial: true) { startChat() }
        .onChange(of: openedPanel == .liveChat) { _, open in chat.setVisible(open) }
        .onChange(of: playerController.isPlaying) {
            chat.report(isPlaying: playerController.isPlaying, position: playerController.currentTime)
        }
        .background(ChatClock(chat: chat))
        .onChange(of: video.id) { panel = nil }
        .onChange(of: audioQuality) { Task { await playerController.audioQualityChanged() } }
        .task(id: commentsEnabled ? commentsToken : nil) {
            await comments.start(commentsEnabled ? commentsToken : nil)
        }
        .task(id: "\(video.id) \(originalTitles)") {
            guard originalTitles, !LocalMedia.isLocal(video.id) else { return }
            originalTitle = (video.id, await Language.originalTitle(videoId: video.id))
        }
        .task(id: "\(video.id) \(dearrowEnabled)") {
            guard dearrowEnabled, !LocalMedia.isLocal(video.id) else { return }
            deArrowTitle = (video.id, await SharedExtras.deArrowTitle(videoId: video.id))
        }
        .onDisappear { chat.stop() }
    }

    private var pageLayout: some View {
        GeometryReader { geometry in
            let _ = lastSize.value = geometry.size
            page(size: heldSize ?? geometry.size, titleBar: geometry.safeAreaInsets.top)
            // The sidebar sliding changes the width at every frame, as a drag does, and the same
            // text can't be laid out at each of them.
            .onChange(of: geometry.size.width) { stepWhileSliding() }
            .onChange(of: heldWide ?? (geometry.size.width >= 840), initial: true) { _, room in
                hasRoomBeside = room
                hostDownloads()
            }
        }
        // The video, title, buttons and columns follow every step of a resize. `videoPageResize`
        // can be "live" (everything follows) or "hold" (nothing does), to compare.
        .background(LiveResize { dragging in
            let mode = UserDefaults.standard.string(forKey: "videoPageResize")
            resizing = dragging && mode != "live" && mode != "hold"
            heldWide = dragging ? lastSize.value.width >= 840 : nil
            heldSize = dragging && mode == "hold" ? lastSize.value : nil
        })
        // Download, from this page's buttons, opens beside the video. Opening another panel or
        // closing this one puts the choices away.
        .onChange(of: downloads.sheetVideo?.id) { _, id in
            if id == video.id, downloads.panelHost == video.id {
                panel = .download
            } else if panel == .download {
                panel = nil
            }
        }
        .onChange(of: panel) { old, new in
            if old == .download, new != .download, downloads.panelHost == video.id,
               downloads.sheetVideo?.id == video.id {
                downloads.sheetVideo = nil
            }
        }
        // A video that wouldn't play may only be waiting to start.
        .task(id: "\(video.id) \(playerController.errorMessage ?? "")") {
            premiere = nil
            guard playerController.errorMessage != nil, playerController.requestedID == video.id else { return }
            premiere = await SharedUpcoming.premiere(videoId: video.id)
        }
        // The keys are the full screen window's while it's up.
        .background {
            if !appState.videoIsInPlayerScreen {
                PlayerKeys(controller: playerController, appState: appState, videoID: video.id,
                           closePanel: { closeFullScreenPanel() })
            }
        }
        .pageSelection()
        .onChange(of: displayTitle, initial: true) { appState.videoTitle = displayTitle }
    }

    /// Keeps the live chat in step with the player.
    private func followingChat(_ content: some View) -> some View {
        content
            // `.task(id:)` runs when the view appears and again if the id changes.
            .onChange(of: chatSource?.token, initial: true) { startChat() }
            .onChange(of: openedPanel == .liveChat) { _, open in chat.setVisible(open) }
            .onChange(of: playerController.isPlaying) {
            chat.report(isPlaying: playerController.isPlaying, position: playerController.currentTime)
        }
            // In a view of its own: reading the time here would redraw the whole page four times a second.
            .background(ChatClock(chat: chat))
    }

    /// The dislikes and the swapped-in titles.
    private func loadingExtras(_ content: some View) -> some View {
        content
            .task(id: "\(video.id)\(showVoteCounts)") {
                votes = nil
                if showVoteCounts, !LocalMedia.isLocal(video.id) { votes = await SharedExtras.votes(videoId: video.id) }
            }
            .task(id: "\(video.id) \(originalTitles)") {
                guard originalTitles, !LocalMedia.isLocal(video.id) else { return }
                originalTitle = (video.id, await Language.originalTitle(videoId: video.id))
            }
            .task(id: "\(video.id) \(dearrowEnabled)") {
                guard dearrowEnabled, !LocalMedia.isLocal(video.id) else { return }
                deArrowTitle = (video.id, await SharedExtras.deArrowTitle(videoId: video.id))
            }
    }

    private var mainBody: some View {
        loadingExtras(followingChat(pageLayout))
        .onChange(of: video.id) { old, _ in
            if downloads.sheetVideo?.id == old { downloads.sheetVideo = nil }
            hostDownloads()
            panel = nil
            ChatWindow.shared.forgetPanel(tab: appState)
            descriptionOpen = false
            commentsOpen = false
        }
        // The Saved comments page asked for this video's.
        .onChange(of: appState.savedCommentsRequest, initial: true) {
            if appState.savedCommentsRequest == video.id { commentsOpen = true }
        }
        .task(id: commentsEnabled ? commentsToken : nil) {
            await comments.start(commentsEnabled ? commentsToken : nil)
        }
        // "Open videos in fullscreen".
        .onChange(of: playerController.fullscreenRequests, initial: false) {
            if !isAway { appState.setVideoFullscreen(true) }
        }
        .task(id: video.id) {
            // Once for each video: coming back to the tab mustn't take the player back.
            guard claimed != video.id else { return }
            await playHere()
        }
        .onChange(of: isAway) { _, away in
            playerController.setPage(pageID, visible: !away)
            if away {
                appState.setVideoFullscreen(false)
                appState.isTheaterMode = false
            }
        }
        .onAppear {
            // Again after coming back from another page, which stopped it.
            startChat()
            playerController.setPage(pageID, visible: !isAway)
            hostDownloads()
        }
        .onDisappear {
            chat.stop()
            ChatWindow.shared.forgetPanel(tab: appState)
            appState.setVideoFullscreen(false)
            appState.isTheaterMode = false
            leaveDownloads()
            // Keeps playing in the mini player.
            playerController.setPage(pageID, visible: false)
        }
    }

    private func suggestingShorts(_ content: some View) -> some View {
        content
            // Android suggests the Shorts player once for a video of 80 seconds or less that isn't
            // part of a queue, a second after it opens. (Its wording says two minutes.)
            .task(id: "\(video.id) \(Int(shown.duration ?? 0))") {
                guard shortsPrompt, !shortsPlayerDisabled, shortsEnabled, suggestedShortsFor != video.id,
                      !LocalMedia.isLocal(video.id), playerController.queue.videos.count <= 1,
                      let duration = shown.duration, duration > 0, duration <= 80 else { return }
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                suggestedShortsFor = video.id
                suggestsShorts = true
            }
            .onChange(of: video.id) { suggestsShorts = false }
            .alert("Play Mode Suggestion", isPresented: $suggestsShorts) {
                Button("Shorts Player") { appState.moveToShortsPlayer(shown, controller: playerController) }
                Button("Close", role: .cancel) {}
            } message: {
                Text("This video is less than 2 minutes long. Would you like to switch to a specialized player?")
            }
    }

    /// Takes the player for this page and plays its video.
    private func playHere() async {
        claimed = video.id
        playerController.claim(for: appState.tabID)
        playerController.setPage(pageID, visible: true)
        await playerController.play(video)
    }

    /// The video's picture, while another tab has the player.
    private var awayPlayer: some View {
        ZStack {
            Color.black
            AsyncImage(url: video.thumbnailURL) { image in
                image.resizable().aspectRatio(contentMode: .fit)
            } placeholder: {
                Color.black
            }
            .opacity(0.5)
            Button("Play Here", systemImage: "play.fill") { Task { await playHere() } }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.extraLarge)
        }
        .clipped()
    }

    /// Takes the download choices for this video while there's a column to put them in. A
    /// window made narrow gets the sheet back.
    private func hostDownloads() {
        if hasRoomBeside {
            downloads.panelHost = video.id
            if downloads.sheetVideo?.id == video.id { panel = .download }
        } else if downloads.panelHost == video.id {
            downloads.panelHost = nil
            if panel == .download { panel = nil }
        }
    }

    private func leaveDownloads() {
        if panel == .download { panel = nil }
        guard downloads.panelHost == video.id else { return }
        if downloads.sheetVideo?.id == video.id { downloads.sheetVideo = nil }
        downloads.panelHost = nil
    }

    /// The chapters belong to this page's video once it's the one loaded.
    private var hasChapters: Bool {
        playerController.info?.video.id == video.id && !playerController.chapters.isEmpty
    }

    /// A transcript is read from the captions, so it needs a track.
    private var hasTranscript: Bool {
        playerController.info?.video.id == video.id && !playerController.captionTracks.isEmpty
    }

    /// Where this video's chat starts: the live chat of a stream, or the replay of a finished one.
    private var chatSource: (token: String, isReplay: Bool)? {
        guard liveChatEnabled, let source = playerController.chatSource, source.videoId == video.id
        else { return nil }
        return (source.token, source.isReplay)
    }

    private func startChat() {
        guard let chatSource, !ChatWindow.shared.isOpen else { return chat.stop() }
        chat.start(videoId: video.id, token: chatSource.token, isReplay: chatSource.isReplay,
                   visible: openedPanel == .liveChat)
        chat.report(isPlaying: playerController.isPlaying, position: playerController.currentTime)
    }

    private var showsComments: Bool {
        commentsEnabled && commentsToken != nil && playerController.info?.isLive != true
    }

    /// One scrolling page, as on the website.
    private func page(size: CGSize, titleBar: CGFloat) -> some View {
        let wide = heldWide ?? (size.width >= 840)
        let theater = appState.isTheaterMode
        let opened = openedPanel
        let hasSide = wide && (showRelated || playerController.queue.isVisible || opened != nil)
        let sideWidth = min(max(size.width * 0.3, 320), 420)
        let mainWidth = size.width - 40 - (hasSide ? sideWidth + 20 : 0)
        // The player is the full width of its column, as Android's is: a short window scrolls to the
        // title rather than put black bars beside the video. Theater mode, which Android doesn't
        // have, stays within the window.
        let height = max(theater ? min(size.width * 9 / 16, size.height - 110) : mainWidth * 9 / 16, 180)

        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    if theater {
                        watchPlayer(proxy: proxy, side: wide, theater: true).frame(height: height)
                    }
                    HStack(alignment: .top, spacing: 20) {
                        mainColumn(proxy: proxy, wide: wide, width: size.width, mainWidth: mainWidth,
                                   playerHeight: theater ? nil : height)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if hasSide {
                            // As on the website, the queue and panels reach a little below the video,
                            // about to the foot of the title; never past the bottom of the window.
                            let beside = theater ? min(mainWidth * 9 / 16, size.height - 150)
                                : min(mainWidth * 9 / 16 + 27, size.height - 40)
                            let panelHeight = max(beside, 400)
                            VStack(spacing: 12) {
                                sideContent(asGrid: false, panelHeight: panelHeight, listWidth: stepped(sideWidth))
                            }
                                .frame(width: sideWidth)
                                .id("panel")
                        }
                    }
                    .padding(20)
                }
                // Held, it keeps its width whatever the window does, clipped or with room spare.
                .frame(width: heldSize?.width)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            // The page runs on behind a see-through title bar, so the glow carries up into it.
            // Once scrolled, a blur of our own keeps the title readable: the hidden toolbar
            // background takes the system's scroll edge effect with it.
            .scrollEdgeEffectHidden(true, for: .top)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 4 }
                action: { _, away in withAnimation(.easeOut(duration: 0.2)) { scrolled = away } }
            .overlay { TitleBarBlur(height: titleBar).opacity(scrolled ? 1 : 0) }
            .background {
                if ambientGlow, !theater, !appState.videoIsInPlayerScreen { PageGlow(anchor: glow) }
            }
        }
        .modifier(SeeThroughTitleBar())
    }

    /// Under (or, outside theater mode, including) the player. [playerHeight] is nil in theater
    /// mode, where the player is above both columns.
    private func mainColumn(proxy: ScrollViewProxy, wide: Bool, width: CGFloat, mainWidth: CGFloat,
                            playerHeight: CGFloat?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let playerHeight {
                watchPlayer(proxy: proxy, side: wide, theater: false)
                    .frame(height: playerHeight)
                    .thumbnailShape()
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { glow.player = $0 }
            }
            if playerController.requestedID == video.id, !playerController.isLoading,
               premiere == nil, let message = playerController.errorMessage {
                PlayerErrorPanel(videoId: video.id, title: message)
            }
            titleAndActions(width: mainWidth, openCollaborators: wide ? { panel = .collaborators } : nil)
            descriptionBox
                .frame(width: stepped(mainWidth))
            if let chatSource, openedPanel != .liveChat {
                chatCard(isReplay: chatSource.isReplay)
            }
            if !wide {
                sideContent(asGrid: width >= 600, panelHeight: nil, listWidth: stepped(mainWidth))
            }
            if showsComments {
                Group {
                    if !wide, commentsPreview, !commentsOpen {
                        commentsTeaser
                    } else {
                        commentsSection()
                    }
                }
                .frame(width: stepped(mainWidth), alignment: .leading)
                .id("comments")
            } else if commentsEnabled, playerController.info?.video.id == video.id,
                      playerController.commentsTurnedOff {
                Label("Comments are turned off", systemImage: "bubble.left.and.exclamationmark.bubble.right")
                    .foregroundStyle(.secondary)
            }
        }
        // In one column the panel is in here, and the comments below it move with it.
        .animation(wide ? nil : panelMotion(open: openedPanel != nil), value: openedPanel)
    }

    /// [side] is whether there's a column for panels; without one the player opens popovers.
    private func watchPlayer(proxy: ScrollViewProxy, side: Bool, theater: Bool) -> some View {
        let open: (VideoPanel) -> Void = { wanted in
            if wanted == .queue {
                ChatWindow.shared.forgetPanel(tab: appState)
                panel = nil
                queueOpen = true
            } else {
                panel = wanted
            }
            // In theater mode the column is below the player, so bring it into view.
            if theater { Task { withAnimation { proxy.scrollTo("panel", anchor: .top) } } }
        }
        return player(
            openPanel: side ? open : nil,
            openComments: showsComments ? {
                commentsOpen = true
                withAnimation { proxy.scrollTo("comments", anchor: .top) }
            } : nil
        )
    }

    private var playingInFullScreen: some View {
        Button { appState.showPlayerScreen() } label: {
            VStack(spacing: 8) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.largeTitle)
                Text("Playing in full screen")
                    .font(.headline)
            }
            .foregroundStyle(.white.opacity(0.7))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tooltip("Show the Full Screen Player")
        .clickable()
    }

    @ViewBuilder
    private func player(openPanel: ((VideoPanel) -> Void)?, openComments: (() -> Void)?,
                        glowBehind: Bool = false) -> some View {
        if isAway {
            awayPlayer
        } else {
            livePlayer(openPanel: openPanel, openComments: openComments, glowBehind: glowBehind)
        }
    }

    private func livePlayer(openPanel: ((VideoPanel) -> Void)?, openComments: (() -> Void)?,
                            glowBehind: Bool) -> some View {
        // The video is in the full screen window: it isn't drawn twice.
        let away = appState.videoIsInPlayerScreen && !isPlayerScreen
        return ZStack {
            if ambientMode, !glowBehind, !away {
                AmbientPicture().clipped()
            }
            // Picture in Picture stays with the page's picture, which outlives the full screen one.
            PlayerSurface(playerController: playerController, ownsPictureInPicture: !isPlayerScreen,
                          clearBackground: ambientMode,
                          gravity: [.resizeAspect, .resize, .resizeAspectFill][resizeMode])
                // Kept in place while away, to have the picture back the moment it returns.
                .opacity(away ? 0 : 1)
            if away {
                playingInFullScreen
            } else {
                EndPicture()
                    .modifier(AsideWhileMoving(part: .picture))
                PlayerOverlay(title: shown.title, openPanel: openPanel, openComments: openComments,
                              fills: appState.isTheaterMode || isPlayerScreen, resizeMode: $resizeMode)
                    .modifier(AsideWhileMoving(part: .controls))
                if playerController.showsStats {
                    PlayerStatsView()
                }
                if playerController.isLoading {
                    ProgressView().controlSize(.large)
                } else if let premiere, playerController.requestedID == video.id {
                    PremiereView(premiere: premiere, videoID: video.id) { Task { await playerController.retry() } }
                } else if let message = playerController.errorMessage {
                    ContentUnavailableView("Can't Play This Video", systemImage: "exclamationmark.triangle", description: Text(message))
                        .foregroundStyle(.white)
                }
            }
        }
        .background(glowBehind ? Color.clear : .black)
    }

    /// The video alone, or beside a panel: as on Android's tablet, a panel narrows the video
    /// rather than covering it. The player keeps its place, so opening one doesn't interrupt it.
    ///
    /// One animation moves both, so they can't come apart: scaling the video to its new size
    /// instead ran out of step with the panel, and scaled the title and controls with it.
    private func fullScreen(height: CGFloat) -> some View {
        let open = openedPanel != nil
        let slide = panelMotion(open: open)
        return ZStack(alignment: .trailing) {
            player(openPanel: { togglePanel($0) },
                   openComments: showsComments ? { togglePanel(.comments) } : nil,
                   glowBehind: true)
                .padding(.trailing, open ? Self.panelRoom : 0)
            ZStack {
                if let opened = openedPanel {
                    let shape = RoundedRectangle(cornerRadius: Design.panelRadius, style: .continuous)
                    AfterSlide { fullScreenPanel(opened, height: height) }
                        .frame(width: Self.panelRoom - 24)
                        .frame(maxHeight: .infinity)
                        .background(Self.panelScrim)
                        .clipShape(shape)
                        // The player bar's glass, so both read as the same thing floating.
                        .glassBackground(in: shape)
                        .padding([.horizontal, .bottom], 12)
                        // Below the toolbar, which would take the clicks on the panel's header.
                        .padding(.top, Self.toolbarRoom)
                        .environment(\.colorScheme, .dark)
                        .transition(.move(edge: .trailing))
                }
            }
        }
        .animation(slide, value: open)
        // One glow behind the video and the panel, so the glass has something to show.
        .background {
            ZStack {
                Color.black
                if ambientMode { AmbientPicture().clipped() }
            }
        }
        .ignoresSafeArea()
    }

    /// Steadies what's read on a panel's glass, whatever glow is behind it.
    private static let panelScrim = Color(nsColor: .windowBackgroundColor).opacity(0.5)

    /// The width a full screen panel takes from the video, its margins included.
    private static let panelRoom: CGFloat = 404
    private static let toolbarRoom: CGFloat = 56

    private func togglePanel(_ wanted: VideoPanel) {
        // For a first press of Comments that showed nothing: was the click lost, or was the
        // panel already set? `log show --predicate 'category == "panels"' --last 1h`
        Logger(subsystem: "io.github.aedev.flow.mac", category: "panels").notice(
            "toggle \(String(describing: wanted), privacy: .public), was \(String(describing: panel), privacy: .public), showing \(String(describing: openedPanel), privacy: .public), full \(appState.isVideoFullscreen)")
        panel = panel == wanted ? nil : wanted
    }

    @ViewBuilder
    private func fullScreenPanel(_ opened: VideoPanel, height: CGFloat) -> some View {
        switch opened {
        case .queue:
            QueuePanel(onCollapse: { panel = nil }, columnHeight: height - Self.toolbarRoom - 12)
        case .comments:
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    commentsHeader
                    Spacer(minLength: 0)
                    IconButton("Close", systemImage: "xmark", shortcut: "Esc") { panel = nil }
                        .buttonStyle(.glass)
                        .buttonBorderShape(.circle)
                }
                .padding(14)
                ScrollView { commentsSection(header: false).padding([.horizontal, .bottom], 14) }
            }
        case .description:
            VStack(spacing: 0) {
                PanelHeader(title: "Description") { panel = nil }
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(displayTitle).font(.title3.bold())
                        if let facts { Text(facts).font(.headline) }
                        if let descriptionText { TranslatableText(text: descriptionText) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                }
            }
        default:
            panelView(opened)
        }
    }

    /// Escape closes an open full screen panel before it leaves full screen.
    private func closeFullScreenPanel() -> Bool {
        guard isPlayerScreen, openedPanel != nil else { return false }
        panel = nil
        return true
    }

    /// The open panel, unless this video has nothing to put in it.
    private var openedPanel: VideoPanel? {
        (panel == .chapters && !hasChapters) || (panel == .transcript && !hasTranscript)
            || (panel == .liveChat && chatSource == nil)
            || (panel == .collaborators && collaborators.isEmpty)
            || (panel == .comments && !showsComments) ? nil : panel
    }

    /// Android's expressive motion, the quicker one for closing, stopping without a bounce.
    private func panelMotion(open: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: open ? 0.32 : 0.22, dampingFraction: 1)
    }

    /// The open panel, or the queue when none is, with related videos below. In one column
    /// ([panelHeight] nil) the queue stays where it is.
    @ViewBuilder
    private func sideContent(asGrid: Bool, panelHeight: CGFloat?, listWidth: CGFloat?) -> some View {
        let opened = openedPanel
        // Beside the video the panel takes the queue's place, so the two are laid over each
        // other; in one column they follow each other. One layout, so the queue's list stays.
        let layout = panelHeight == nil ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(ZStackLayout(alignment: .top))
        VStack(spacing: 0) {
            layout {
                if opened == nil || panelHeight == nil {
                    QueueColumn(height: panelHeight ?? 400)
                }
                if let opened {
                    AfterSlide { panelView(opened) }
                        .frame(height: panelHeight ?? 440)
                        .background(Self.panelScrim)
                        .clipShape(.rect(cornerRadius: Design.panelRadius, style: .continuous))
                        .glassEffect(.regular, in: .rect(cornerRadius: Design.panelRadius, style: .continuous))
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .padding(.bottom, opened != nil || playerController.queue.isVisible ? 12 : 0)
            upNext(asGrid: asGrid)
                .frame(width: listWidth)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        // The box comes in and what's below moves down, in the full screen panel's motion.
        .animation(panelMotion(open: opened != nil), value: opened)
    }

    /// The widest step that fits, during a resize; nil, so the column's own width, otherwise.
    private func stepWhileSliding() {
        // A drag of the window's edge has its own start and end (`LiveResize`).
        guard heldWide == nil else { return }
        resizing = true
        settling?.cancel()
        settling = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, heldWide == nil else { return }
            resizing = false
        }
    }

    private func stepped(_ width: CGFloat) -> CGFloat? {
        resizing ? (width / 40).rounded(.down) * 40 : nil
    }

    @ViewBuilder
    private func panelView(_ opened: VideoPanel) -> some View {
        switch opened {
        case .queue, .comments, .description: EmptyView()
        case .chapters: ChaptersPanel { panel = nil }
        case .transcript: TranscriptPanel(video: shown) { panel = nil }
        case .liveChat:
            LiveChatPanel(chat: chat, isReplay: chatSource?.isReplay == true,
                          onClose: { panel = nil }, onPopOut: popOutChat)
        case .collaborators:
            VStack(spacing: 0) {
                PanelHeader(title: "Collaborators") { panel = nil }
                Divider()
                ScrollView { CollaboratorList(collaborators: playerController.collaborators) }
            }
        case .download: DownloadSheet(video: shown) { panel = nil }.id(video.id)
        }
    }

    private var descriptionText: String? {
        guard playerController.info?.video.id == video.id,
              let text = playerController.info?.description, !text.isEmpty else { return nil }
        return text
    }

    /// DeArrow's title when it has one, as on Android; what's saved keeps the video's own.
    private var displayTitle: String {
        (dearrowEnabled && deArrowTitle?.id == video.id ? deArrowTitle?.title : nil)
            ?? (originalTitles && originalTitle?.id == video.id ? originalTitle?.title : nil)
            ?? shown.title
    }

    /// "1,234 views · 2 days ago", with whichever parts are known.
    private var facts: String? {
        let parts = [shown.viewCount.map { "\($0.formatted()) views" },
                     // Android has one date setting for under the title and one for the description.
                     shown.dateText(descriptionOpen ? .description : .watch)].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The title, then the channel on the left and the buttons on the right.
    @ViewBuilder
    private func titleAndActions(width: CGFloat, openCollaborators: (() -> Void)?) -> some View {
        if hashtagsAboveTitle, playerController.info?.video.id == video.id, !playerController.hashtags.isEmpty {
            HStack(spacing: 6) {
                ForEach(playerController.hashtags, id: \.self) { tag in
                    Button("#\(tag)") { searchHashtag(tag) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tint)
                        .hoverHelp("Search #\(tag)")
                        .clickable()
                }
            }
            .font(.callout)
            .lineLimit(1)
        }
        // DeArrow's title wins; otherwise "Original titles" decides.
        Text(displayTitle)
            .font(.title2.bold())
            .lineLimit(titleLines == 0 ? nil : titleLines)
            .selectableText()
            .hoverHelp(displayTitle)
        if width >= 640 {
            HStack(spacing: 16) {
                channelRow(openList: openCollaborators)
                actions(.trailing)
            }
        } else {
            channelRow(openList: openCollaborators)
            actions(.leading)
        }
    }

    private func channelRow(openList: (() -> Void)?) -> some View {
        HStack(spacing: 10) {
            if !collaborators.isEmpty {
                CollaborationRow(collaborators: collaborators, openList: openList)
            } else if let channelId = shown.channelId {
                let channel = Channel(id: channelId, name: shown.channelName)
                VideoChannelAvatar(video: shown, size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    PageLink(channel) {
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
    /// As on YouTube's website, a click anywhere on the closed box opens it; links and buttons in
    /// it keep their own clicks, and only "Show less" closes it.
    private var descriptionBox: some View {
        let expandable = descriptionText != nil || hasChapters || hasTranscript
            || playerController.descriptionExtras != DescriptionExtras()
        let opens = expandable && !descriptionOpen
        return VStack(alignment: .leading, spacing: 8) {
            if let facts {
                Text(facts).font(.headline)
            }
            Group {
                if let descriptionText {
                    TranslatableText(text: descriptionText)
                } else {
                    Text("No description.")
                }
            }
            .lineLimit(descriptionOpen ? nil : 3)
            .fixedSize(horizontal: false, vertical: true)
            if descriptionOpen {
                DescriptionExtrasView(extras: playerController.descriptionExtras)
            }
            if descriptionOpen, hasChapters {
                chapterStrip
            }
            if descriptionOpen, hasTranscript {
                Button("Show transcript") { panel = .transcript }
                    .clickable()
                    .hoverHelp("Read along with the captions")
            }
            if expandable {
                Button(descriptionOpen ? "Show less" : "...more") { descriptionOpen.toggle() }
                    .buttonStyle(.plain)
                    .fontWeight(.semibold)
                    .clickable()
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelSurface()
        .overlay {
            RoundedRectangle(cornerRadius: Design.panelRadius, style: .continuous)
                .fill(.primary.opacity(opens && pointerOnDescription ? 0.04 : 0))
                .allowsHitTesting(false)
        }
        .contentShape(Rectangle())
        .onTapGesture { if opens { descriptionOpen = true } }
        .pointerStyle(opens ? .link : nil)
        .onHover { pointerOnDescription = $0 }
    }

    /// Android's card that opens the chat, which starts closed.
    private func chatCard(isReplay: Bool) -> some View {
        let away = ChatWindow.shared.isOpen
        let name = isReplay ? "Chat replay" : "Live chat"
        return Button { panel = .liveChat } label: {
            HStack(spacing: 10) {
                if !isReplay { Circle().fill(.red).frame(width: 8, height: 8) }
                Image(systemName: "bubble.left.and.bubble.right")
                Text(away ? "\(name) is in its own window" : name).font(.headline)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .padding(12)
            .panelSurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
        .hoverHelp(away ? "Bring the chat window forward" : isReplay ? "Show the chat replay" : "Show the live chat")
    }

    private var chapterStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Chapters").font(.headline)
                Spacer()
                Button("View all") { panel = .chapters }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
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
                                .thumbnailShape(Design.rowThumbnailRadius)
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
                    Text(comments.title).font(.headline)
                    Spacer()
                    Image(systemName: "chevron.down")
                }
                if let latest = comments.comments.first {
                    (Text(verbatim: "\(latest.author): ")
                        + LinkedText.text(AttributedString(latest.text), of: latest.text, emojis: latest.emojis))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .onAppear { LinkedText.load(latest.emojis) }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .panelSurface()
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
        .hoverHelp("Show comments")
    }

    /// The count and the order.
    private var commentsHeader: some View {
        HStack(spacing: 20) {
            Text(comments.title).font(.title3.bold())
            let hasSaved = comments.showsSaved || library.data.savedComments.contains { $0.targetId == video.id }
            if comments.sorts.count > 1 || hasSaved {
                Menu {
                    ForEach(Array(comments.sortTitles.enumerated()), id: \.offset) { index, title in
                        Toggle(title, isOn: Binding(
                            get: { !comments.showsSaved && comments.sortIndex == index },
                            set: { _ in Task { await comments.choose(index) } }
                        ))
                    }
                    if hasSaved {
                        Toggle("Saved", isOn: Binding(get: { comments.showsSaved }, set: { comments.showsSaved = $0 }))
                    }
                } label: {
                    Label("Sort by", systemImage: "line.3.horizontal.decrease")
                        .pillLabel()
                }
                .glassPill()
                .hoverHelp("Sort comments")
                .clickable()
            }
            if !comments.comments.isEmpty {
                Button {
                    if comments.isSearchOpen { comments.closeSearch() } else { comments.isSearchOpen = true }
                } label: {
                    Label(comments.isSearchOpen ? "Close search" : "Search comments",
                          systemImage: comments.isSearchOpen ? "xmark" : "magnifyingglass")
                        .pillLabel()
                }
                .glassPill()
                .hoverHelp(comments.isSearchOpen ? "Close search" : "Search comments")
                .clickable()
            }
        }
    }

    /// [header] is off where the count and order sit in a panel's own top row.
    private func commentsSection(header: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if header { commentsHeader }
            CommentsList(store: comments, canFollow: true)
                .environment(\.commentTarget, SavedCommentTarget(video, isShort: false))
        }
        // Android dots the seek bar with the comments while Timed is the chosen order.
        .onChange(of: comments.isTimed ? comments.comments.compactMap(\.timedSeconds) : [], initial: true) { _, marks in
            playerController.commentMarks = playerController.info?.isLive == true ? [] : marks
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
        // One glass capsule split in two, as tall as the buttons beside it.
        return HStack(spacing: 0) {
            Button {
                library.toggleLike(shown, description: playerController.info?.description)
            } label: {
                Label(likes > 0 ? compact(likes) : (liked ? "Liked" : "Like"),
                      systemImage: liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                    .labelStyle(.titleAndIcon)
                    .padding(.horizontal, 12)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .hoverHelp(liked ? "Remove Like" : "Like")
            Divider().frame(height: 16)
            Button {
                library.toggleDislike(shown, description: playerController.info?.description)
            } label: {
                Group {
                    if dislikes > 0 {
                        Label(compact(dislikes), systemImage: disliked ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                            .labelStyle(.titleAndIcon)
                    } else {
                        Label("Dislike", systemImage: disliked ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                            .labelStyle(.iconOnly)
                    }
                }
                .padding(.horizontal, 12)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .hoverHelp(disliked ? "Remove Dislike" : "Dislike")
        }
        .buttonStyle(.plain)
        .frame(height: 28)
        .glassEffect(.regular.interactive(), in: .capsule)
        .fixedSize()
    }

    private func compact(_ count: Int) -> String { count.formatted(.number.notation(.compactName)) }

    private func actions(_ alignment: Alignment) -> some View {
        WatchActionRow(
            video: shown,
            isLive: playerController.info?.video.id == shown.id && playerController.info?.isLive == true,
            likeDislike: likeDislike,
            alignment: alignment
        )
    }

    private func searchHashtag(_ tag: String) {
        appState.pendingSearch = "#\(tag)"
        appState.dismissVideo()
        appState.path = NavigationPath()
        appState.selectedSection = .search
    }

    /// The related videos cut where a playlist or Shorts shelf sits, as YouTube orders them.
    private var relatedSegments: [(videos: [Video], shelf: RelatedShelf?)] {
        let videos = related
        let shelves = showCollections ? playerController.relatedShelves.sorted { $0.after < $1.after } : []
        var segments: [(videos: [Video], shelf: RelatedShelf?)] = []
        var start = 0
        for shelf in shelves {
            let end = min(max(shelf.after, start), videos.count)
            segments.append((Array(videos[start..<end]), shelf))
            start = end
        }
        segments.append((Array(videos[start...]), nil))
        return segments
    }

    @ViewBuilder
    private func shelfView(_ shelf: RelatedShelf, margin: CGFloat) -> some View {
        switch shelf.content {
        case .playlist(let playlist, let byline):
            PageLink(playlist) {
                HStack(spacing: 10) {
                    AsyncImage(url: playlist.thumbnailURL) { image in
                        image.resizable().aspectRatio(contentMode: .fill)
                    } placeholder: {
                        Color.secondary.opacity(0.2)
                    }
                    .frame(width: 168, height: 94)
                    .thumbnailShape(Design.rowThumbnailRadius)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: playlist.id.hasPrefix("RD") ? "dot.radiowaves.left.and.right" : "list.triangle")
                            .font(.caption)
                            .padding(5)
                            .background(.black.opacity(0.7), in: Capsule())
                            .foregroundStyle(.white)
                            .padding(4)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(playlist.title).font(.headline).lineLimit(2)
                        if !byline.isEmpty {
                            Text(byline).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .clickable()
        case .shorts(let title, let found):
            let shorts = library.visible(found)
            if shortsEnabled, !shorts.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title.isEmpty ? "Shorts" : title).font(.headline)
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(alignment: .top, spacing: 12) {
                            ForEach(Array(shorts.enumerated()), id: \.element.id) { index, short in
                                ShortsLink(ShortsSelection(shorts: shorts, index: index)) {
                                    ShortCard(video: short)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .pageRow(margin: margin)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder
    private func upNext(asGrid: Bool) -> some View {
        if !related.isEmpty {
            // Lazy, so resizing the window lays out the rows on screen and not every related video.
            LazyVStack(alignment: .leading, spacing: 8) {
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
                ForEach(Array(relatedSegments.enumerated()), id: \.offset) { _, segment in
                    if asGrid {
                        VideoGrid(videos: segment.videos, isInset: false)
                    } else {
                        ForEach(segment.videos) { video in
                            VideoLink(video) { VideoRow(video: video) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    VideoMenuItems(video: video)
                                }
                        }
                    }
                    // Up next as a grid means one column, full width, so its Shorts can reach the edges.
                    if let shelf = segment.shelf { shelfView(shelf, margin: asGrid ? 20 : 0) }
                }
                if playerController.relatedLoadFailed {
                    Button("Couldn't load more. Try Again") { Task { await playerController.loadMoreRelated() } }
                        .frame(maxWidth: .infinity)
                        .capsuleButton()
                } else if let token = playerController.relatedContinuation {
                    // Lazy, so the next page is only asked for once the end scrolls into view.
                    LazyVStack {
                        LoadMoreRow { await playerController.loadMoreRelated() }.id(token)
                    }
                }
            }
        }
    }
}

/// The last size seen, without redrawing anything when it changes.
private final class SizeBox {
    var value = CGSize.zero
}

/// Told when a drag that resizes the window (or a column) begins and ends.
private struct LiveResize: NSViewRepresentable {
    let changed: (Bool) -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) { view.changed = changed }

    final class Watcher: NSView {
        var changed: ((Bool) -> Void)?

        override func viewWillStartLiveResize() {
            super.viewWillStartLiveResize()
            changed?(true)
        }

        override func viewDidEndLiveResize() {
            super.viewDidEndLiveResize()
            changed?(false)
        }
    }
}

/// A blur as tall as the title bar, fading out just below it.
private struct TitleBarBlur: View {
    let height: CGFloat
    private static let fade: CGFloat = 16

    var body: some View {
        Rectangle()
            .fill(.regularMaterial)
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0),
                                       .init(color: .black, location: height / (height + Self.fade)),
                                       .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .frame(height: height + Self.fade)
            .frame(maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea(.container, edges: .top)
            .allowsHitTesting(false)
    }
}

/// An empty box until it has slid into place, so a heavy panel (a long chat) doesn't hold up
/// the slide by being built during it.
private struct AfterSlide<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var ready = false

    var body: some View {
        ZStack {
            if ready || reduceMotion {
                content().transition(.opacity)
            } else {
                Color.clear
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(330))
            withAnimation(.easeOut(duration: 0.12)) { ready = true }
        }
    }
}

/// Tells the live chat the time, in whole seconds as on Android.
struct ChatClock: View {
    let chat: LiveChatModel
    @Environment(PlayerController.self) private var controller

    var body: some View {
        Color.clear
            .onChange(of: Int(controller.currentTime)) {
                chat.report(isPlaying: controller.isPlaying, position: controller.currentTime)
            }
    }
}
