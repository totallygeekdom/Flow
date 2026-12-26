import SwiftUI
import AppKit
import FlowCore

/// Listening with the picture off, in a small panel laid out like Apple Music's MiniPlayer.
/// It stands in for Android's Background button, audio bar and audio control card. The main
/// window hides while it's up and comes back when it closes.
///
/// Not the same as `MiniPlayer`, the video in the corner of the main window.
///
/// It's an AppKit window rather than a SwiftUI `Window` scene. macOS draws its window buttons,
/// rounded corners and shadow; they sit where Apple's do because the window has an empty toolbar,
/// and the "…" and glass capsule are a title bar accessory beside them so they take clicks. It
/// has a small and an artwork layout it snaps between, at any width, and grows downwards for the
/// queue.
@MainActor
final class ListeningWindow: NSObject, NSWindowDelegate {
    static let shared = ListeningWindow()
    /// One width for both layouts, dragged and remembered, from Apple Music's narrowest up.
    static let minWidth: CGFloat = 320
    static let maxWidth: CGFloat = 960
    static let widthKey = "listeningWindowWidth"
    static let largeKey = "listeningWindowLarge"
    static let smallHeight: CGFloat = 154

    /// The panel's contents, or the controls in its title bar, with the app's models in them;
    /// set once at launch.
    var content: ((_ inTitlebar: Bool) -> AnyView)?
    /// What the panel and its title bar controls both need to know.
    let state = ListeningPanelState()

    private var window: PanelWindow?
    private var isOpen = false
    /// The windows put away to make room, to be brought back.
    private var hidden: [NSWindow] = []
    /// The video whose page was showing when the panel opened.
    private var pageVideoID: String?
    /// The animation from one size to the other, while it runs, and what steps it.
    private var settle: (from: Shape, to: Shape, below: CGFloat, start: CFTimeInterval)?
    /// What the green button goes back to, while the window is zoomed.
    private var unzoomed: Shape?
    private var link: CADisplayLink?
    /// The window as it was when the edge being dragged was picked up.
    private var drag: (size: NSSize, progress: CGFloat)?
    /// False until the window has taken its first size, which shouldn't be animated.
    private var hasFitted = false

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
        state.reset()
        state.progress = UserDefaults.standard.bool(forKey: Self.largeKey) ? 1 : 0
        // Zero when nothing is saved yet, which is raised to the narrowest.
        state.width = Self.clamped(UserDefaults.standard.double(forKey: Self.widthKey))
        hasFitted = false
        unzoomed = nil
        fill(panel, with: content)
        panel.makeKeyAndOrderFront(nil)
        hidden.forEach(putAway)
    }

    /// Back to the main window, picture on. Playback carries on.
    func close(player: PlayerController, appState: AppState) {
        guard isOpen else { return }
        isOpen = false
        stopSettling()
        player.setSoundOnly(false)
        let windows = hidden
        hidden = []
        windows.forEach { $0.makeKeyAndOrderFront(nil) }
        // The queue or autoplay may have moved on since: the video page follows.
        if let pageVideoID, let video = player.nowPlaying, video.id != pageVideoID,
           appState.openedVideo != nil, player.pageOwner == appState.tabID {
            appState.replaceOpenedVideo(video)
        }
        window?.orderOut(nil)
        // Later: this may be running inside one of the panel's own buttons.
        Task {
            guard !isOpen, let window else { return }
            window.contentView = nil
            while !window.titlebarAccessoryViewControllers.isEmpty {
                window.removeTitlebarAccessoryViewController(at: 0)
            }
        }
    }

    /// The window buttons only show under the pointer.
    func showButtons(_ show: Bool) {
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window?.standardWindowButton(button)?.isHidden = !show
        }
    }

    /// The see-through material with the panel on it, and the controls in the title bar.
    private func fill(_ panel: PanelWindow, with content: (Bool) -> AnyView) {
        let blur = NSVisualEffectView()
        blur.material = .popover
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.frame = NSRect(origin: .zero, size: panel.frame.size)
        let host = NSHostingView(rootView: content(false))
        // The window's size is set by `fit`, not by the hosting view, and the panel goes up
        // under the title bar.
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.frame = blur.bounds
        host.autoresizingMask = [.width, .height]
        blur.addSubview(host)
        // Geometry, not hit testing: the pointer over the title bar is still over the panel.
        blur.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                            owner: panel, userInfo: nil))
        panel.onHover = { [weak self] over in self?.state.isHovering = over }
        panel.contentView = blur

        let controls = NSTitlebarAccessoryViewController()
        controls.layoutAttribute = .trailing
        let bar = NSHostingView(rootView: content(true))
        bar.sizingOptions = []
        bar.safeAreaRegions = []
        bar.frame = NSRect(x: 0, y: 0, width: 192, height: 52)
        controls.view = bar
        panel.addTitlebarAccessoryViewController(controls)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        window?.onClose?()
        return false
    }

    func windowShouldZoom(_ window: NSWindow, toFrame newFrame: NSRect) -> Bool { false }

    func setOnTop(_ onTop: Bool) { window?.level = onTop ? .floating : .normal }

    // MARK: Size

    /// While an edge is dragged the window follows it between the two sizes, the layouts fading
    /// into each other; letting go settles on the nearer one.
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        guard let drag else { return sender.frame.size }
        // Measured from where the drag began.
        let across = frameSize.width - drag.size.width
        let down = frameSize.height - drag.size.height
        let startHeight = Self.playerHeight(at: drag.progress, width: drag.size.width)
        var width = Self.clamped(drag.size.width + across)
        if drag.progress > 0.5, abs(across) >= 0.5 {
            // A side or corner of the artwork: it grows and shrinks, always 16:9.
            let along = down * 16 / 9
            width = Self.clamped(drag.size.width + (abs(across) > abs(along) ? across : along))
            state.progress = 1
        } else {
            // Otherwise the height picks the layout and the width stays with the pointer. Pulled
            // past the artwork's own height, the artwork gets bigger.
            let height = startHeight + down
            if height > width * 9 / 16 { width = Self.clamped(height * 16 / 9) }
            let artwork = width * 9 / 16
            state.progress = min(max((height - Self.smallHeight) / (artwork - Self.smallHeight), 0), 1)
        }
        state.width = width
        // Whatever is open under the player keeps its height.
        let below = drag.size.height - startHeight
        return NSSize(width: width, height: Self.playerHeight(at: state.progress, width: width) + below)
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        guard let window else { return }
        stopSettling()
        unzoomed = nil
        drag = (window.frame.size, state.progress)
        state.isResizing = true
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        drag = nil
        state.isResizing = false
        UserDefaults.standard.set(Double(state.width), forKey: Self.widthKey)
        setLarge(state.progress > 0.5)
    }

    /// The player part of the window, part way between small (0) and large (1).
    static func playerHeight(at progress: CGFloat, width: CGFloat) -> CGFloat {
        smallHeight + (width * 9 / 16 - smallHeight) * progress
    }

    private static func clamped(_ width: CGFloat) -> CGFloat { min(max(width, minWidth), maxWidth) }

    /// The layout, the width and where the window's top left corner is.
    private struct Shape {
        var progress: CGFloat
        var width: CGFloat
        var topLeft: NSPoint
    }

    private var shape: Shape {
        let frame = window?.frame ?? .zero
        return Shape(progress: state.progress, width: state.width, topLeft: NSPoint(x: frame.minX, y: frame.maxY))
    }

    /// Switches between the small layout and the artwork, keeping the width.
    func setLarge(_ large: Bool) {
        unzoomed = nil
        var target = shape
        target.progress = large ? 1 : 0
        animate(to: target)
    }

    /// The green button: the artwork as big as it goes on this screen, and on the next click back
    /// to the layout, width and place from before.
    @objc private func zoomClicked() {
        if let previous = unzoomed {
            unzoomed = nil
            animate(to: previous)
            return
        }
        guard let window, let visible = window.screen?.visibleFrame else { return }
        let below = window.frame.height - Self.playerHeight(at: state.progress, width: state.width)
        let width = Self.clamped(min(visible.width, (visible.height - below) * 16 / 9))
        // Zoomed already, from last time: the click makes it its narrowest instead.
        if state.progress == 1, abs(state.width - width) < 1 {
            animate(to: Shape(progress: 1, width: Self.minWidth, topLeft: shape.topLeft))
            return
        }
        unzoomed = shape
        // Moved as far as it takes to stay on the screen.
        let x = max(min(window.frame.minX, visible.maxX - width), visible.minX)
        let y = min(max(window.frame.maxY, visible.minY + width * 9 / 16 + below), visible.maxY)
        animate(to: Shape(progress: 1, width: width, topLeft: NSPoint(x: x, y: y)))
    }

    /// Stepped here, once for each frame the screen draws, so the window and the layout move
    /// together.
    private func animate(to target: Shape) {
        UserDefaults.standard.set(target.progress > 0.5, forKey: Self.largeKey)
        UserDefaults.standard.set(Double(target.width), forKey: Self.widthKey)
        stopSettling()
        guard let window, let view = window.contentView else { return }
        let below = window.frame.height - Self.playerHeight(at: state.progress, width: state.width)
        settle = (shape, target, below, CACurrentMediaTime())
        let link = view.displayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let settle else { return stopSettling() }
        let t = CGFloat(min(max((link.targetTimestamp - settle.start) / 0.28, 0), 1))
        // Ease out: quick off the mark, gentle into place.
        let eased = 1 - pow(1 - t, 3)
        func between(_ from: CGFloat, _ to: CGFloat) -> CGFloat { from + (to - from) * eased }
        state.progress = between(settle.from.progress, settle.to.progress)
        state.width = between(settle.from.width, settle.to.width)
        let height = Self.playerHeight(at: state.progress, width: state.width) + settle.below
        setSize(NSSize(width: state.width, height: height),
                topLeft: NSPoint(x: between(settle.from.topLeft.x, settle.to.topLeft.x),
                                 y: between(settle.from.topLeft.y, settle.to.topLeft.y)))
        if t >= 1 { stopSettling() }
    }

    private func stopSettling() {
        link?.invalidate()
        link = nil
        settle = nil
    }

    /// Matches the window to its contents when something opens or closes under the player.
    func fit(_ size: CGSize) {
        // During a drag or an animation the window leads and the contents follow.
        guard let window, settle == nil, !state.isResizing, size.height > 0,
              abs(window.frame.width - size.width) > 0.5 || abs(window.frame.height - size.height) > 0.5 else { return }
        setSize(size, animated: hasFitted)
        hasFitted = true
    }

    /// Keeps the top edge where it is, unless told where the top left corner goes.
    private func setSize(_ size: NSSize, topLeft: NSPoint? = nil, animated: Bool = false) {
        guard let window else { return }
        let corner = topLeft ?? NSPoint(x: window.frame.minX, y: window.frame.maxY)
        let frame = NSRect(x: corner.x, y: corner.y - size.height, width: size.width, height: size.height)
        guard animated else {
            window.setFrame(frame, display: true)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().setFrame(frame, display: true)
        }
    }

    private func makeWindow() -> PanelWindow {
        let window = PanelWindow(contentRect: NSRect(x: 0, y: 0, width: Self.minWidth, height: Self.smallHeight),
                                 styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                 backing: .buffered, defer: false)
        window.delegate = self
        window.title = "Mini Player"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        // No full screen, so the green button is a zoom button, as on Apple's.
        window.collectionBehavior = [.fullScreenNone]
        let zoom = window.standardWindowButton(.zoomButton)
        zoom?.target = self
        zoom?.action = #selector(zoomClicked)
        zoom?.isEnabled = true
        zoom?.toolTip = "Zoom"
        window.standardWindowButton(.closeButton)?.toolTip = "Close and Return to Flow"
        window.standardWindowButton(.miniaturizeButton)?.toolTip = "Minimize"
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

    private final class PanelWindow: NSWindow {
        var onClose: (() -> Void)?
        var onHover: ((Bool) -> Void)?
        override func mouseEntered(with event: NSEvent) { onHover?(true) }
        override func mouseExited(with event: NSEvent) { onHover?(false) }
    }
}

@MainActor
@Observable
final class ListeningPanelState {
    var isHovering = false
    var showsTranscript = false
    let transcriptModel = TranscriptModel()
    var showsVolume = false
    var showsSleepTimer = false
    var showsShare = false
    /// The width of both layouts.
    var width = ListeningWindow.minWidth
    /// 0 small, 1 large, in between while being resized.
    var progress: CGFloat = 0
    /// An edge is being dragged.
    var isResizing = false

    /// Under the pointer, or while something opened from a control is still up.
    var showsControls: Bool { !isResizing && (isHovering || showsVolume || showsSleepTimer || showsShare) }

    func reset() {
        (isHovering, showsTranscript, showsVolume, showsSleepTimer, showsShare) = (false, false, false, false, false)
        isResizing = false
        transcriptModel.picked = nil
    }
}

struct ListeningWindowView: View {
    private enum Drawer { case queue, transcript }

    @Environment(PlayerController.self) private var controller
    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @AppStorage("listeningWindowShowsQueue") private var showsQueue = false
    @AppStorage("listeningWindowOnTop") private var onTop = false
    /// Which half this is: the controls in the title bar, or the panel.
    private let inTitlebar: Bool

    /// Written out because the private properties would make the automatic one private.
    init(inTitlebar: Bool) {
        self.inTitlebar = inTitlebar
    }

    private var state: ListeningPanelState { ListeningWindow.shared.state }
    private var video: Video? { controller.info?.video ?? controller.nowPlaying }
    private var hasQueue: Bool { controller.queue.isVisible }
    private var showsControls: Bool { state.showsControls }
    private var isLarge: Bool { state.progress > 0.5 }
    private var playerHeight: CGFloat { ListeningWindow.playerHeight(at: state.progress, width: width) }
    private var width: CGFloat { state.width }
    @Environment(\.colorScheme) private var colorScheme
    /// The video's picture, loaded once for both sizes so changing size never blanks it.
    @State private var picture: NSImage?
    private var drawer: Drawer? {
        if state.showsTranscript, !controller.captionTracks.isEmpty { return .transcript }
        return showsQueue && hasQueue ? .queue : nil
    }

    var body: some View {
        if inTitlebar { titlebarControls } else { panel }
    }

    /// Beside the window buttons: "…" (the large size has it lower down) and the capsule.
    private var titlebarControls: some View {
        HStack(spacing: 8) {
            if showsControls {
                if !isLarge { moreMenu }
                capsule
            }
        }
        .padding(.trailing, 8)
        .frame(width: 192, height: 52, alignment: .trailing)
        // Over the large size's picture they're light on dark, like the controls below.
        .environment(\.colorScheme, isLarge ? .dark : colorScheme)
        .disabled(AppLock.shared.locked)
    }

    private var panel: some View {
        VStack(spacing: 0) {
            // Both layouts while part way, fading into each other.
            ZStack(alignment: .top) {
                if state.progress < 1 {
                    smallPlayer
                        .frame(height: ListeningWindow.smallHeight, alignment: .top)
                        .opacity(1 - state.progress)
                }
                if state.progress > 0 {
                    largePlayer.opacity(state.progress)
                }
            }
            .frame(width: width, height: playerHeight, alignment: .top)
            .clipped()
            // Drags the panel by any part of the player that isn't a control.
            .contentShape(Rectangle())
            .gesture(WindowDragGesture())
            if let video {
                switch drawer {
                case .queue: ListeningQueue()
                case .transcript:
                    // The lines alone, as Apple Music shows lyrics: the button that opened it closes it.
                    TranscriptPanel(video: video, onClose: { state.showsTranscript = false }, bare: state.transcriptModel)
                        .frame(height: 420)
                case nil: EmptyView()
                }
            }
        }
        .frame(width: width)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { ListeningWindow.shared.fit($0) }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(PlayerKeys(controller: controller, appState: appState, videoID: nil, isListeningWindow: true))
        // What was removed, with its Undo: the main window's banners can't be seen from here.
        .overlay { PlayerNoticeBanner() }
        .overlay(alignment: .bottom) { ActionToastView() }
        .task(id: video?.thumbnailURL) {
            guard let url = video?.thumbnailURL,
                  let (data, _) = try? await URLSession.shared.data(from: url), !Task.isCancelled else { return }
            picture = NSImage(data: data)
        }
        // The queue emptied: its list closes with it.
        .onChange(of: hasQueue) { if !hasQueue { showsQueue = false } }
        .onChange(of: showsControls, initial: true) { ListeningWindow.shared.showButtons(showsControls) }
        .onChange(of: onTop, initial: true) { ListeningWindow.shared.setOnTop(onTop) }
        // Anything that sends the main window somewhere (a link, a notification, a menu) shows it.
        .onChange(of: appState.path.count) { leave() }
        .onChange(of: appState.videoKey) { leave() }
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
            // The pointer swaps what's playing for the window buttons and the title bar
            // controls, as Apple Music does.
            Group {
                if !showsControls, let video {
                    nowPlaying(video)
                } else {
                    Color.clear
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
            Picture(image: picture)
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
        Picture(image: picture)
            .frame(width: width, height: playerHeight)
            .overlay {
                if showsControls {
                    // A second, blurred copy, faded in from the middle down: no hard edge.
                    Picture(image: picture)
                        .blur(radius: 24, opaque: true)
                        .overlay(Color.black.opacity(0.3))
                        .mask(LinearGradient(stops: [.init(color: .clear, location: blurStart(170, least: 0.05)),
                                                     .init(color: .black, location: blurStart(115, least: 0.4))],
                                             startPoint: .top, endPoint: .bottom))
                }
            }
            .overlay { if controller.isLoading { ProgressView() } }
            .overlay(alignment: .bottom) {
                if showsControls, let video {
                    VStack(spacing: 6) {
                        HStack(spacing: 8) {
                            titles(video, size: 14)
                            likeButton(video)
                            moreMenu
                        }
                        ListeningTimeline()
                        transport
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                    // Always on the darkened picture, whatever the system is set to.
                    .environment(\.colorScheme, .dark)
                }
            }
            .clipped()
    }

    /// Where on the picture a point this far above its bottom is, as a gradient location.
    private func blurStart(_ aboveBottom: CGFloat, least: CGFloat) -> CGFloat {
        max(least, 1 - aboveBottom / playerHeight)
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

    /// Transcript (Apple's lyrics), queue and volume in one piece of glass.
    private var capsule: some View {
        HStack(spacing: 4) {
            capsuleButton(controller.captionTracks.isEmpty ? "No Transcript" : "Transcript",
                          "quote.bubble", isOn: drawer == .transcript) {
                state.showsTranscript.toggle()
            }
            .disabled(controller.captionTracks.isEmpty)
            if hasQueue {
                capsuleButton(drawer == .queue ? "Hide Queue" : "Show Queue", "list.bullet", isOn: drawer == .queue) {
                    showsQueue = drawer != .queue
                    state.showsTranscript = false
                }
            }
            capsuleButton("Volume", "speaker.wave.2.fill", isOn: state.showsVolume) { state.showsVolume.toggle() }
                .popover(isPresented: Bindable(state).showsVolume, arrowEdge: .bottom) { volumeSlider }
        }
        .padding(3)
        .glassEffect(.regular, in: .capsule)
    }

    private func capsuleButton(_ label: String, _ symbol: String, isOn: Bool,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .frame(width: 40, height: 30)
                .background(Color.primary.opacity(isOn ? 0.15 : 0), in: .capsule)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .tooltip(label)
    }

    private var volumeSlider: some View {
        SlimSlider(label: "Volume", value: Binding(
            get: { Double(controller.volume) },
            set: { controller.volume = Float($0) }
        ), range: 0...1, color: .primary, trackOpacity: 0.12, fillOpacity: 0.55)
        .frame(width: 140)
        .padding(14)
    }

    private var moreMenu: some View {
        Menu {
            // Apple's own names for switching between the two sizes.
            Button(isLarge ? "Hide Large Artwork" : "Show Large Artwork") { ListeningWindow.shared.setLarge(!isLarge) }
            Toggle("Keep on Top", isOn: $onTop)
            Divider()
            Picker("Playback Speed", selection: Binding(get: { controller.rate }, set: { controller.chooseSpeed($0) })) {
                ForEach(PlayerController.rateOptions, id: \.self) { Text("\($0.formatted())×").tag($0) }
            }
            .pickerStyle(.menu)
            Button("Sleep Timer…") { state.showsSleepTimer = true }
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
            if drawer == .transcript, let video {
                Divider()
                TranscriptMenuItems(video: video, model: state.transcriptModel)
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
        .popover(isPresented: Bindable(state).showsSleepTimer) { SleepTimerPanel() }
        // On its own view: two popovers on one don't both open.
        .background { Color.clear.popover(isPresented: Bindable(state).showsShare) { shareChoice } }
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
                Button("Share…") { Task { state.showsShare = true } }
                Button("Copy Video Link") {
                    library.copyLink(link.absoluteString)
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
            // A single video has nothing to shuffle: Autoplay takes the place. With a queue it's
            // above the queue's list.
            if hasQueue {
                symbolButton(controller.queue.isShuffled ? "Shuffle Off" : "Shuffle", "shuffle", size: 17,
                             isOn: controller.queue.isShuffled) {
                    controller.queue.setShuffled(!controller.queue.isShuffled)
                }
            } else {
                symbolButton(controller.autoplay ? "Autoplay On" : "Autoplay Off", "infinity", size: 17,
                             isOn: controller.autoplay && !controller.isLooping) {
                    controller.autoplay.toggle()
                }
                .disabled(controller.isLooping)
            }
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
        // Close under the times, as Apple has it.
        .padding(.top, -6)
    }

    private var repeatLabel: String {
        switch controller.repeatMode {
        case .off: "Repeat Off"
        case .all: "Repeat All"
        case .one: "Repeat One"
        }
    }

    /// A bare symbol. Shuffle, Autoplay and repeat are dimmed until they're on.
    private func symbolButton(_ label: String, _ symbol: String, size: CGFloat, isOn: Bool? = nil,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .symbolSwap(symbol)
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
                    color: .primary,
                    trackOpacity: 0.12,
                    fillOpacity: 0.55,
                    knobOnHoverOnly: true,
                    onEditingChanged: { controller.isScrubbing = $0 }
                )
                HStack {
                    Text(time(controller.currentTime))
                    Spacer()
                    Text("−" + time(controller.duration - controller.currentTime))
                }
                .font(.system(size: 10).monospacedDigit())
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
    let image: NSImage?

    var body: some View {
        Color.clear
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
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
    /// The row a dragged video is over.
    @State private var dropTarget: String?

    var body: some View {
        let rows = self.rows
        let current = min(max(controller.queue.currentIndex, -1), rows.count - 1)
        VStack(spacing: 10) {
            Button { controller.autoplay.toggle() } label: {
                Label("Autoplay", systemImage: "infinity")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .background(Color.primary.opacity(controller.autoplay && !controller.isLooping ? 0.15 : 0.06), in: .capsule)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(controller.isLooping)
            .help(controller.autoplay ? "Autoplay is on" : "Autoplay is off")
            .padding(.horizontal, 12)
            .padding(.top, 10)
            // Not a `List`: removing its table view from this window crashed the app, when AppKit
            // asked the dismantled list for rows on the way out. Watch Later, about 300 rows.
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if current > 0 {
                            heading("History", detail: nil)
                            ForEach(rows.prefix(current)) { row in line(row, count: rows.count) }
                        }
                        heading("Continue Playing",
                                detail: controller.queue.title.map { "From \($0)" } ?? "Playlist queue")
                            .id(Self.continueID)
                        ForEach(rows.dropFirst(current + 1)) { row in movable(row, rows: rows, after: current) }
                    }
                    .padding(.horizontal, 12)
                }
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
        .padding(.vertical, 6)
    }

    private func line(_ row: Row, count: Int) -> some View {
        content(row, count: count)
            .padding(.vertical, 5)
            .overlay(alignment: .bottom) { Divider().padding(.leading, 44) }
    }

    /// A video still to come, which can be dragged onto another to take its place.
    private func movable(_ row: Row, rows: [Row], after current: Int) -> some View {
        line(row, count: rows.count)
            .background(Color.primary.opacity(dropTarget == row.id ? 0.1 : 0), in: .rect(cornerRadius: 6))
            .draggable(row.id)
            .dropDestination(for: String.self) { ids, _ in
                guard let dragged = rows.first(where: { $0.id == ids.first }),
                      dragged.index > current, dragged.index != row.index else { return false }
                controller.queue.move(from: dragged.index, to: row.index)
                return true
            } isTargeted: { over in
                if over { dropTarget = row.id } else if dropTarget == row.id { dropTarget = nil }
            }
    }

    private func content(_ row: Row, count: Int) -> some View {
        HStack(spacing: 10) {
            // A tap rather than a `Button`, which would keep the drag from starting.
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
            .onTapGesture { controller.playQueueVideo(at: row.index) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { controller.playQueueVideo(at: row.index) }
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
