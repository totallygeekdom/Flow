import SwiftUI
import AppKit
import FlowCore

/// Listening with the picture off, in a small panel laid out like Apple Music's MiniPlayer.
/// It stands in for Android's Background button, audio bar and audio control card. The main
/// window hides while it's up and comes back when it closes.
///
/// Not the same as `MiniPlayer`, the video in the corner of the main window.
///
/// It's an AppKit window rather than a SwiftUI `Window` scene: it has no title bar, draws its own
/// rounded translucent background and window buttons, has two sizes it snaps between when
/// dragged (as Apple's does), and grows downwards for the queue.
@MainActor
final class ListeningWindow: NSObject, NSWindowDelegate {
    static let shared = ListeningWindow()
    /// The two widths. The large one is wide enough for a video's 16:9 picture to hold the controls.
    static let smallWidth: CGFloat = 372
    static let largeWidth: CGFloat = 480
    static let largeKey = "listeningWindowLarge"

    /// The panel's contents with the app's models in them; set once at launch.
    var content: (() -> AnyView)?

    private var window: PanelWindow?
    private var isOpen = false
    /// The windows put away to make room, to be brought back.
    private var hidden: [NSWindow] = []
    /// The video whose page was showing when the panel opened.
    private var pageVideoID: String?

    func open(player: PlayerController, appState: AppState) {
        // Shorts have their own player, and there's nothing to listen to with nothing loaded.
        guard player.requestedID != nil, !player.loopsCurrentVideo else { return }
        if isOpen {
            window?.deminiaturize(nil)
            window?.makeKeyAndOrderFront(nil)
            return
        }
        guard let content else { return }
        isOpen = true
        pageVideoID = player.isOnVideoPage ? player.requestedID : nil
        if player.pictureInPicture?.isPictureInPictureActive == true { player.togglePictureInPicture() }
        appState.setVideoFullscreen(false)
        // Before hiding: Auto Picture-in-Picture leaves a sound-only video alone, as on Android.
        player.setSoundOnly(true)
        hidden = NSApp.windows.filter { $0.isVisible && $0.canBecomeMain }

        let panel = window ?? makeWindow()
        window = panel
        panel.onClose = { [weak self] in self?.close(player: player, appState: appState) }
        let host = NSHostingView(rootView: content())
        // The window's size is set by `fit`, not by the hosting view.
        host.sizingOptions = []
        panel.contentView = host
        panel.makeKeyAndOrderFront(nil)
        hidden.forEach(putAway)
    }

    /// Back to the main window, picture on. Playback carries on.
    func close(player: PlayerController, appState: AppState) {
        guard isOpen else { return }
        isOpen = false
        player.setSoundOnly(false)
        let windows = hidden
        hidden = []
        windows.forEach { $0.makeKeyAndOrderFront(nil) }
        // The queue or autoplay may have moved on since: the video page follows.
        if let pageVideoID, let video = player.nowPlaying, video.id != pageVideoID,
           !appState.path.isEmpty, appState.videoPages[appState.path.count] == true {
            appState.path.removeLast()
            appState.path.append(video)
        }
        window?.orderOut(nil)
        // Later: this may be running inside one of the panel's own buttons.
        Task {
            if !isOpen { window?.contentView = nil }
        }
    }

    func minimise() { window?.miniaturize(nil) }

    func setOnTop(_ onTop: Bool) { window?.level = onTop ? .floating : .normal }

    /// Dragging an edge switches between the two sizes, with nothing in between.
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        let size = sender.frame.size
        let large = UserDefaults.standard.bool(forKey: Self.largeKey)
        let grew = frameSize.width > size.width + 24 || frameSize.height > size.height + 24
        let shrank = frameSize.width < size.width - 24 || frameSize.height < size.height - 24
        if !large, grew { UserDefaults.standard.set(true, forKey: Self.largeKey) }
        if large, shrank { UserDefaults.standard.set(false, forKey: Self.largeKey) }
        return size
    }

    /// Matches the window to its contents, keeping the top edge where it is.
    func fit(_ size: CGSize) {
        guard let window, size.height > 0, window.frame.size != size else { return }
        let frame = NSRect(x: window.frame.minX, y: window.frame.maxY - size.height,
                           width: size.width, height: size.height)
        window.setFrame(frame, display: true)
        window.invalidateShadow()
    }

    private func makeWindow() -> PanelWindow {
        let window = PanelWindow(contentRect: NSRect(x: 0, y: 0, width: 372, height: 156),
                                 styleMask: [.borderless, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.delegate = self
        window.title = "Mini Player"
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.center()
        // Comes back where you left it.
        window.setFrameAutosaveName("listening")
        return window
    }

    /// A full screen window has to leave full screen before it can be hidden.
    private func putAway(_ window: NSWindow) {
        guard window.styleMask.contains(.fullScreen) else {
            window.orderOut(nil)
            return
        }
        Task {
            let exits = NotificationCenter.default.notifications(named: NSWindow.didExitFullScreenNotification, object: window)
            let waiting = Task {
                for await _ in exits {
                    if isOpen { window.orderOut(nil) }
                    break
                }
            }
            // Leaving the video's full screen may already be taking the window out of it.
            try? await Task.sleep(for: .seconds(1.5))
            if isOpen, window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
            try? await Task.sleep(for: .seconds(3))
            waiting.cancel()
        }
    }

    /// A borderless window can't take the keyboard or close with ⌘W unless it says so.
    private final class PanelWindow: NSWindow {
        var onClose: (() -> Void)?
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }
        override func performClose(_ sender: Any?) { onClose?() }
    }
}

struct ListeningWindowView: View {
    private enum Drawer { case queue, transcript }

    @Environment(PlayerController.self) private var controller
    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @AppStorage(ListeningWindow.largeKey) private var isLarge = false
    @AppStorage("listeningWindowShowsQueue") private var showsQueue = false
    @AppStorage("listeningWindowOnTop") private var onTop = false
    @State private var showsTranscript = false
    @State private var isHovering = false
    @State private var showsVolume = false
    @State private var showsSleepTimer = false
    @State private var showsShare = false

    private var video: Video? { controller.info?.video ?? controller.nowPlaying }
    private var hasQueue: Bool { controller.queue.isVisible }
    private var showsControls: Bool { isHovering || showsVolume || showsSleepTimer || showsShare }
    private var width: CGFloat { isLarge ? ListeningWindow.largeWidth : ListeningWindow.smallWidth }
    private var drawer: Drawer? {
        if showsTranscript, !controller.captionTracks.isEmpty { return .transcript }
        return showsQueue && hasQueue ? .queue : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            if isLarge { largePlayer } else { smallPlayer }
            if let video {
                switch drawer {
                case .queue: ListeningQueue()
                case .transcript: TranscriptPanel(video: video) { showsTranscript = false }.frame(height: 420)
                case nil: EmptyView()
                }
            }
        }
        .frame(width: width)
        .background(TranslucentBackground())
        .clipShape(.rect(cornerRadius: TranslucentBackground.radius, style: .continuous))
        // Drags the panel by any part that isn't a control.
        .gesture(WindowDragGesture())
        .onHover { isHovering = $0 }
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { ListeningWindow.shared.fit($0) }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(PlayerKeys(controller: controller, appState: appState, videoID: nil, isListeningWindow: true))
        // What was removed, with its Undo: the main window's banners can't be seen from here.
        .overlay { PlayerNoticeBanner() }
        .overlay(alignment: .bottom) { ActionToastView() }
        .onChange(of: onTop, initial: true) { ListeningWindow.shared.setOnTop(onTop) }
        // Anything that sends the main window somewhere (a link, a notification, a menu) shows it.
        .onChange(of: appState.path.count) { leave() }
        .onChange(of: appState.selectedSection) { leave() }
        .onChange(of: appState.sharedLink?.id) { _, id in if id != nil { leave() } }
        // "New Playlist…" asks for the name in the main window.
        .onChange(of: library.nameRequest?.id) { _, id in if id != nil { leave() } }
        // Playback closed (the sleep timer, say): nothing left to listen to.
        .onChange(of: controller.requestedID) { _, id in if id == nil { leave() } }
    }

    private func leave() {
        ListeningWindow.shared.close(player: controller, appState: appState)
    }

    // MARK: Small

    private var smallPlayer: some View {
        VStack(spacing: 6) {
            // The pointer swaps what's playing for the window's buttons, as Apple Music does.
            Group {
                if showsControls {
                    HStack(spacing: 8) {
                        windowButtons
                        Spacer()
                        moreMenu
                        capsule
                    }
                } else if let video {
                    nowPlaying(video)
                }
            }
            .frame(height: 42)
            .padding(.bottom, 8)
            ListeningTimeline()
            transport
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private func nowPlaying(_ video: Video) -> some View {
        HStack(spacing: 10) {
            Picture(url: video.thumbnailURL)
                .frame(width: 42, height: 42)
                .overlay { if controller.isLoading { ProgressView().controlSize(.small) } }
                .clipShape(.rect(cornerRadius: 7, style: .continuous))
            titles(video, size: 15)
            Image(systemName: "waveform")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.secondary)
                .symbolEffect(.variableColor.iterative, options: .repeating, isActive: controller.isPlaying)
                .frame(width: 30)
                .accessibilityHidden(true)
        }
    }

    // MARK: Large

    /// The picture alone; under the pointer, the controls on a picture blurred towards the bottom.
    private var largePlayer: some View {
        Picture(url: video?.thumbnailURL)
            .frame(width: width, height: width * 9 / 16)
            .overlay {
                if showsControls {
                    // A second, blurred copy, faded in from the middle down: no hard edge.
                    Picture(url: video?.thumbnailURL)
                        .blur(radius: 24, opaque: true)
                        .overlay(Color.black.opacity(0.3))
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0.15),
                                                     .init(color: .black, location: 0.6)],
                                             startPoint: .top, endPoint: .bottom))
                }
            }
            .overlay { if controller.isLoading { ProgressView() } }
            .overlay(alignment: .top) {
                if showsControls {
                    HStack {
                        windowButtons
                        Spacer()
                        capsule
                    }
                    .padding(12)
                }
            }
            .overlay(alignment: .bottom) {
                if showsControls, let video {
                    VStack(spacing: 6) {
                        HStack(spacing: 8) {
                            titles(video, size: 16)
                            likeButton(video)
                            moreMenu
                        }
                        ListeningTimeline()
                        transport
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                }
            }
            .clipped()
    }

    private func likeButton(_ video: Video) -> some View {
        let liked = library.isLiked(video)
        return Button { library.toggleLike(video, description: controller.info?.description) } label: {
            Image(systemName: liked ? "hand.thumbsup.fill" : "hand.thumbsup")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .tooltip(liked ? "Remove Like" : "Like")
    }

    // MARK: Pieces both sizes use

    private func titles(_ video: Video, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            ScrollingText(text: video.title, font: .system(size: size, weight: .bold))
            ScrollingText(text: video.channelName, font: .system(size: size - 1))
                .foregroundStyle(.secondary)
        }
    }

    private var windowButtons: some View {
        HStack(spacing: 8) {
            trafficLight(.red, "xmark", "Close and Return to Flow") { leave() }
            trafficLight(.yellow, "minus", "Minimize") { ListeningWindow.shared.minimise() }
            trafficLight(.green, "arrow.up.left.and.arrow.down.right", "Back to Flow") { leave() }
        }
    }

    /// Transcript (Apple's lyrics), queue and volume in one piece of glass.
    private var capsule: some View {
        HStack(spacing: 4) {
            capsuleButton(controller.captionTracks.isEmpty ? "No Transcript" : "Transcript",
                          "quote.bubble", isOn: drawer == .transcript) {
                showsTranscript.toggle()
            }
            .disabled(controller.captionTracks.isEmpty)
            capsuleButton(!hasQueue ? "No Queue" : drawer == .queue ? "Hide Queue" : "Show Queue",
                          "list.bullet", isOn: drawer == .queue) {
                showsQueue = drawer != .queue
                showsTranscript = false
            }
            .disabled(!hasQueue)
            capsuleButton("Volume", "speaker.wave.2.fill", isOn: showsVolume) { showsVolume.toggle() }
                .popover(isPresented: $showsVolume, arrowEdge: .bottom) { volumeSlider }
        }
        .padding(3)
        .glassEffect(.regular, in: .capsule)
    }

    private func trafficLight(_ color: Color, _ symbol: String, _ label: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Circle()
                .fill(color)
                .frame(width: 14, height: 14)
                .overlay {
                    Image(systemName: symbol).font(.system(size: 7, weight: .black)).foregroundStyle(.black.opacity(0.55))
                }
        }
        .buttonStyle(.plain)
        .tooltip(label)
    }

    private func capsuleButton(_ label: String, _ symbol: String, isOn: Bool,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .frame(width: 40, height: 30)
                .background(.white.opacity(isOn ? 0.22 : 0), in: .capsule)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .tooltip(label)
    }

    private var volumeSlider: some View {
        SlimSlider(label: "Volume", value: Binding(
            get: { Double(controller.volume) },
            set: { controller.volume = Float($0) }
        ), range: 0...1)
        .frame(width: 140)
        .padding(14)
    }

    private var moreMenu: some View {
        Menu {
            // Apple's own names for switching between the two sizes.
            Button(isLarge ? "Hide Large Artwork" : "Show Large Artwork") { isLarge.toggle() }
            Toggle("Keep on Top", isOn: $onTop)
            Divider()
            Picker("Playback Speed", selection: Binding(get: { controller.rate }, set: { controller.chooseSpeed($0) })) {
                ForEach(PlayerController.rateOptions, id: \.self) { Text("\($0.formatted())×").tag($0) }
            }
            .pickerStyle(.menu)
            Button("Sleep Timer…") { showsSleepTimer = true }
            if !controller.chapters.isEmpty {
                Menu("Chapters") {
                    ForEach(Array(controller.chapters.enumerated()), id: \.offset) { _, chapter in
                        Button(chapter.title) { controller.seek(to: chapter.start) }
                    }
                }
            }
            if let video { videoItems(video) }
            if hasQueue, let video, let removal = library.removal(of: video, from: controller.queue.source) {
                Button(removal.label, role: .destructive, action: removal.action)
            }
            Divider()
            Button("Back to Flow") { leave() }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 36, height: 36)
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .glassEffect(.regular.interactive(), in: .circle)
        .fixedSize()
        .tooltip("More")
        .popover(isPresented: $showsSleepTimer) { SleepTimerPanel() }
        // On its own view: two popovers on one don't both open.
        .background { Color.clear.popover(isPresented: $showsShare) { shareChoice } }
    }

    /// The rows of `VideoMenuItems` that make sense with no page to go to, plus the video page's
    /// Dislike: Like has its own button only in the large size.
    @ViewBuilder
    private func videoItems(_ video: Video) -> some View {
        Divider()
        Menu("Save to Playlist") { SaveMenuItems(video: video) }
        Button(library.isLiked(video) ? "Remove Like" : "Like") {
            library.toggleLike(video, description: controller.info?.description)
        }
        Button(library.isDisliked(video) ? "Remove Dislike" : "Dislike") {
            library.toggleDislike(video, description: controller.info?.description)
        }
        if !LocalMedia.isLocal(video.id) {
            Button("I Want More Like This") { library.menuInterested(video) }
            Button("Not Interested") { library.menuNotInterested(video) }
            if let link = URL(string: "https://www.youtube.com/watch?v=\(video.id)") {
                Divider()
                // The system picker can't open from inside a menu, which closes under it.
                Button("Share…") { Task { showsShare = true } }
                Button("Copy Video Link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(link.absoluteString, forType: .string)
                }
            }
        }
    }

    @ViewBuilder
    private var shareChoice: some View {
        if let video, let link = URL(string: "https://www.youtube.com/watch?v=\(video.id)") {
            ShareLink(item: VideoShare.text(for: video, link: link), preview: SharePreview(video.title)) {
                Label("Share…", systemImage: "square.and.arrow.up").pillLabel()
            }
            .glassPill()
            .padding(12)
        }
    }

    private var transport: some View {
        HStack(spacing: 0) {
            symbolButton(controller.queue.isShuffled ? "Shuffle Off" : "Shuffle", "shuffle", size: 17,
                         isOn: hasQueue && controller.queue.isShuffled) {
                controller.queue.setShuffled(!controller.queue.isShuffled)
            }
            .disabled(!hasQueue)
            Spacer()
            symbolButton("Previous Video", "backward.fill", size: 25) { controller.playPreviousVideo() }
                .disabled(!controller.canPlayPrevious)
            Spacer()
            symbolButton(controller.isPlaying ? "Pause" : "Play",
                         controller.isPlaying ? "pause.fill" : "play.fill", size: 32) {
                controller.togglePlayPause()
            }
            Spacer()
            symbolButton("Next Video", "forward.fill", size: 25) { controller.playNextVideo() }
                .disabled(!controller.canPlayNext)
            Spacer()
            symbolButton(repeatLabel, controller.repeatMode == .one ? "repeat.1" : "repeat", size: 17,
                         isOn: controller.repeatMode != .off) {
                // With no queue there's only this video to repeat.
                if hasQueue { controller.cycleRepeatMode() } else { controller.isLooping.toggle() }
            }
        }
    }

    private var repeatLabel: String {
        switch controller.repeatMode {
        case .off: "Repeat Off"
        case .all: "Repeat All"
        case .one: "Repeat One"
        }
    }

    /// A bare symbol. Shuffle and repeat are dimmed until they're on.
    private func symbolButton(_ label: String, _ symbol: String, size: CGFloat, isOn: Bool? = nil,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(isOn == true ? Color.accentColor : .primary.opacity(isOn == nil ? 1 : 0.6))
                .frame(width: 44, height: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tooltip(label)
    }
}

/// The seek bar and times, in a view of its own: the time changes four times a second.
private struct ListeningTimeline: View {
    @Environment(PlayerController.self) private var controller

    var body: some View {
        VStack(spacing: 4) {
            if controller.info?.isLive == true {
                Button("LIVE") { controller.seekToLive() }
                    .buttonStyle(.glass)
                    .help("Jump to live")
            } else {
                SlimSlider(
                    label: "Position",
                    value: Binding(get: { controller.currentTime }, set: { controller.seek(to: $0) }),
                    range: 0...max(controller.duration, 1),
                    onEditingChanged: { controller.isScrubbing = $0 }
                )
                HStack {
                    Text(time(controller.currentTime))
                    Spacer()
                    Text("−" + time(controller.duration - controller.currentTime))
                }
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
            }
        }
    }

    private func time(_ seconds: Double) -> String {
        Video.format(seconds: max(seconds, 0)) ?? "0:00"
    }
}

/// A video's picture, filling whatever frame it's given.
private struct Picture: View {
    let url: URL?

    var body: some View {
        Color.clear
            .overlay {
                AsyncImage(url: url) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    Rectangle().fill(.quaternary)
                }
            }
            .clipped()
    }
}

/// The queue under the player: Autoplay, then what's already played (scroll up for it) and
/// what's still to come. Android's video queue has no "Clear", so neither does this.
private struct ListeningQueue: View {
    @Environment(PlayerController.self) private var controller
    @Environment(LibraryModel.self) private var library

    private struct Row: Identifiable {
        /// Survives removals and moves: a queue can hold the same video twice.
        let id: String
        let index: Int
        let video: Video
    }

    private var rows: [Row] {
        var seen: [String: Int] = [:]
        return controller.queue.videos.enumerated().map { index, video in
            let occurrence = seen[video.id, default: 0]
            seen[video.id] = occurrence + 1
            return Row(id: "\(video.id)#\(occurrence)", index: index, video: video)
        }
    }

    private static let continueID = "continue"

    var body: some View {
        let rows = self.rows
        let current = min(max(controller.queue.currentIndex, -1), rows.count - 1)
        VStack(spacing: 10) {
            Button { controller.autoplay.toggle() } label: {
                Label("Autoplay", systemImage: "infinity")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .background(.white.opacity(controller.autoplay && !controller.isLooping ? 0.22 : 0.08), in: .capsule)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(controller.isLooping)
            .help(controller.autoplay ? "Autoplay is on" : "Autoplay is off")
            .padding(.horizontal, 12)
            .padding(.top, 10)
            ScrollViewReader { proxy in
                List {
                    if current > 0 {
                        heading("History", detail: nil)
                        ForEach(rows.prefix(current)) { row in line(row, count: rows.count) }
                    }
                    heading("Continue Playing",
                            detail: controller.queue.title.map { "From \($0)" } ?? "Playlist queue")
                        .id(Self.continueID)
                    ForEach(rows.dropFirst(current + 1)) { row in line(row, count: rows.count) }
                        .onMove { source, destination in
                            guard let from = source.first else { return }
                            // Positions here count from the video after the current one; SwiftUI
                            // gives the slot before which to drop, the queue wants where it ends up.
                            let start = current + 1
                            let to = destination > from ? destination - 1 : destination
                            controller.queue.move(from: start + from, to: start + to)
                        }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .onAppear { proxy.scrollTo(Self.continueID, anchor: .top) }
                .onChange(of: controller.queue.currentIndex) {
                    withAnimation { proxy.scrollTo(Self.continueID, anchor: .top) }
                }
            }
            .frame(height: 360)
        }
        .padding(.bottom, 8)
    }

    private func heading(_ title: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 15, weight: .bold))
            if let detail {
                Text(detail).font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .listRowBackground(Color.clear)
    }

    private func line(_ row: Row, count: Int) -> some View {
        content(row, count: count)
            .listRowBackground(Color.clear)
            .alignmentGuide(.listRowSeparatorLeading) { _ in 44 }
    }

    private func content(_ row: Row, count: Int) -> some View {
        HStack(spacing: 10) {
            Button { controller.playQueueVideo(at: row.index) } label: {
                HStack(spacing: 10) {
                    Color.clear
                        .frame(width: 34, height: 34)
                        .overlay {
                            AsyncImage(url: row.video.thumbnailURL) { image in
                                image.resizable().aspectRatio(contentMode: .fill)
                            } placeholder: {
                                Rectangle().fill(.quaternary)
                            }
                        }
                        .clipShape(.rect(cornerRadius: 6, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(row.video.title)
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                        Text(row.video.channelName).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Menu { menu(row, count: count) } label: {
                Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .tooltip("More")
        }
        .contextMenu { menu(row, count: count) }
    }

    @ViewBuilder
    private func menu(_ row: Row, count: Int) -> some View {
        if row.index > 0 {
            Button("Move Up") { controller.queue.move(from: row.index, to: row.index - 1) }
        }
        if row.index < count - 1 {
            Button("Move Down") { controller.queue.move(from: row.index, to: row.index + 1) }
        }
        if row.index != controller.queue.currentIndex {
            Button("Remove from Queue", role: .destructive) { controller.removeFromQueue(at: row.index) }
        }
        // Changes the saved playlist; what's queued and what's playing carry on.
        if let removal = library.removal(of: row.video, from: controller.queue.source) {
            Button(removal.label, role: .destructive, action: removal.action)
        }
        Divider()
        Menu("Save to Playlist") { SaveMenuItems(video: row.video) }
        if !LocalMedia.isLocal(row.video.id) {
            Button("Not Interested") { library.menuNotInterested(row.video) }
        }
    }
}

private extension LibraryModel {
    /// Taking a video off the list the queue came from, when that's Watch Later or a playlist of
    /// yours that still has it. Android's wording and Undo, from its playlist page.
    func removal(of video: Video, from source: LocalList?) -> (label: String, action: () -> Void)? {
        switch source {
        case .watchLater where isInWatchLater(video):
            ("Remove from Watch Later", { self.removeFromWatchLater([video.id]) })
        case .playlist(let id) where data.userPlaylists.first(where: { $0.id == id })?.contains(video.id) == true:
            ("Remove from playlist", { self.removeWithUndo([video.id], from: id) })
        default:
            nil
        }
    }
}

/// One line that slides sideways when it doesn't fit, fading at both ends.
private struct ScrollingText: View {
    let text: String
    let font: Font
    @State private var textWidth: CGFloat = 0
    @State private var width: CGFloat = 0
    @State private var started = Date()

    private let gap: CGFloat = 40
    private let speed: Double = 30
    private let pause: Double = 2

    private var overflows: Bool { textWidth > width + 0.5 }

    var body: some View {
        // Takes the line's height and whatever width there is.
        Text(" ")
            .font(font)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay(alignment: .leading) {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: !overflows)) { context in
                    HStack(spacing: gap) {
                        label.onGeometryChange(for: CGFloat.self) { $0.size.width } action: { textWidth = $0 }
                        if overflows { label }
                    }
                    .offset(x: -offset(at: context.date))
                }
            }
            .clipped()
            .mask {
                LinearGradient(stops: [
                    .init(color: overflows ? .clear : .black, location: 0),
                    .init(color: .black, location: 0.08),
                    .init(color: .black, location: 0.92),
                    .init(color: overflows ? .clear : .black, location: 1),
                ], startPoint: .leading, endPoint: .trailing)
            }
            .onChange(of: text) { started = Date() }
            .help(text)
    }

    private var label: some View {
        Text(text).font(font).lineLimit(1).fixedSize()
    }

    private func offset(at date: Date) -> CGFloat {
        guard overflows else { return 0 }
        let distance = Double(textWidth + gap)
        let elapsed = date.timeIntervalSince(started).truncatingRemainder(dividingBy: pause + distance / speed)
        return CGFloat(max(elapsed - pause, 0) * speed)
    }
}

/// The plain see-through grey of Apple's panel: blurs what's behind the window.
private struct TranslucentBackground: NSViewRepresentable {
    static let radius: CGFloat = 26

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        // A mask, not a layer corner: the blur and the window's shadow follow it.
        let radius = Self.radius
        let side = radius * 2 + 1
        let mask = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        view.maskImage = mask
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
