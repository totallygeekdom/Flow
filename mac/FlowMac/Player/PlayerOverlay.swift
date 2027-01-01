import SwiftUI
import AVFoundation
import FlowCore

/// Floating controls drawn over the video, in the style of the Apple TV app:
/// small pills in the top corners, play/pause in the middle, and the title
/// and a slim scrubber along the bottom. They fade out while you watch and
/// come back when the mouse moves.
struct PlayerOverlay: View {
    @AppStorage("skipSeconds", store: .standard) private var skipSeconds = 10
    @AppStorage("frameStepButtons", store: .standard) private var frameStepButtons = false
    @AppStorage("overlayNextPrevEnabled", store: .standard) private var nextPreviousButtons = true
    @AppStorage("sponsorBlockEnabled") private var sponsorBlockEnabled = false
    @AppStorage("overlaySponsorBlockEnabled", store: .standard) private var sponsorBlockButton = true
    @AppStorage("sbSkipButtonStyle") private var skipButtonStyle = "FULL"
    @AppStorage("speedSliderEnabled") private var speedSlider = false
    @AppStorage("overlayCastEnabled", store: .standard) private var castButton = true
    @AppStorage("airPlayButtonEnabled") private var airPlayButton = true
    @AppStorage("overlayCcEnabled", store: .standard) private var captionsButton = false
    @AppStorage("overlayPipEnabled", store: .standard) private var pipButton = false
    @AppStorage("appPalette") private var palette = "SYSTEM"
    /// The colour Android's progress bars take.
    private var themeColor: Color { ThemePalette.tint(for: palette) ?? .accentColor }
    @AppStorage("overlayAutoplayEnabled", store: .standard) private var autoplayButton = false
    @AppStorage("overlaySpeedIndicatorEnabled", store: .standard) private var speedIndicator = false
    @AppStorage("overlayCommentsEnabled", store: .standard) private var commentsButton = true
    @AppStorage("overlaySleepTimerEnabled", store: .standard) private var sleepTimerButton = true
    @AppStorage("scrubPreviewStyle") private var previewStyle = "STRIP"
    @AppStorage("portraitIdleProgressBar", store: .standard) private var idleProgressBar = "ON_VIDEO"
    @AppStorage("fullscreenZoomToFill", store: .standard) private var zoomToFill = false
    @AppStorage("liveChatEnabled") private var liveChatEnabled = true
    /// The right-hand time: what's left, or the whole length. Android starts on the length.
    @State private var showsRemaining = false
    @AppStorage("sbSubmitEnabled") private var submitButton = false
    @State private var showsSettings = false
    @State private var settingsFromMoon = false
    @State private var settingsPage = PlayerSettingsPage.main
    /// The page the pop-up was opened on: no Back button leads above it.
    @State private var settingsRoot = PlayerSettingsPage.main
    @State private var showsSubmit = false
    @State private var showsQueue = false
    @State private var showsChapters = false
    @State private var showsCast = false
    @Environment(PlayerController.self) private var controller
    @Environment(AppState.self) private var appState
    @Environment(PlayOnModel.self) private var playOn
    @Environment(\.isPlayerScreen) private var isPlayerScreen
    @Environment(\.needsExitButton) private var needsExitButton
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The app's theme: the overlay's body turns dark below this.
    @Environment(\.colorScheme) private var appTheme
    let title: String
    /// Opens a panel beside the video. Nil when there's no side column, so it opens over the player.
    var openPanel: ((VideoPanel) -> Void)?
    /// Opens the comments beside (or under) the video. Nil when the video has none to open.
    var openComments: (() -> Void)?
    /// Theater mode or full screen, where Android's full-screen buttons apply.
    var fills = false
    /// Android's fit (0), stretch (1) and zoom (2), used while the video fills the window.
    @Binding var resizeMode: Int

    @State private var isVisible = true
    /// A menu is open, so the controls it belongs to must stay.
    @State private var menuOpen = false
    @State private var hideTask: Task<Void, Never>?
    @State private var isScrubbing = false
    /// The pointer is over the seek bar, which keeps the controls up.
    @State private var pointerOnBar = false

    var body: some View {
        @Bindable var controller = controller

        ZStack {
            // Captions stay while the controls are hidden.
            CaptionLayer(controlsVisible: isVisible)
            // Play/pause, double-click seek and double-click full screen.
            VideoClickLayer(onPlayPause: showControls)

            if isVisible {
                scrim
                    .allowsHitTesting(false)
                    .transition(.opacity)
                Group {
                    if isPlayerScreen {
                        fullScreenControls(volume: $controller.volume)
                    } else {
                        controls(volume: $controller.volume)
                    }
                }
                .transition(.opacity)
            } else if !fills, idleProgressBar != "OFF" {
                idleProgress
                    .transition(.opacity)
            }

            PaidPromotionChip(videoID: controller.info?.video.id ?? "", controlsVisible: isVisible)

            if let countdown = controller.countdown {
                AutoplayCountdownView(countdown: countdown)
            }

            // The skip button stays while the other controls are hidden, as on Android.
            if let segment = controller.skipButtonSegment {
                skipButton(segment)
            }
        }
        .environment(\.colorScheme, .dark)
        // Any mouse movement over the player brings the controls back,
        // except just after a click hid them on purpose.
        .background(MouseMoveTracker { showControls() })
        .onChange(of: controller.isPlaying) { showControls() }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in menuOpen = true }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in
            menuOpen = false
            showControls()
        }
        .onAppear { showControls() }
        // The title beside the window buttons comes and goes with the controls.
        .onChange(of: isVisible, initial: true) { _, shown in
            if isPlayerScreen { appState.fullScreenControlsShown = shown }
        }
        // "Zoom to fill screen" starts full screen zoomed; leaving it goes back to fit.
        .onChange(of: fills, initial: true) { resizeMode = fills && zoomToFill ? 2 : 0 }
        .animation(.easeInOut(duration: 0.25), value: isVisible)
        // The bar, and what sits above it, move together as the graph comes and goes.
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: showsGraph)
    }

    private func controls(volume: Binding<Float>) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                topLeftPill
                Spacer()
                volumePill(volume: volume)
            }
            Spacer()
            // While in Picture in Picture the system draws its own
            // "playing in Picture in Picture" picture here.
            if !controller.isPictureInPictureActive {
                centerButtons
            }
            Spacer()
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.title3.weight(.semibold))
                        .lineLimit(1)
                        .shadow(radius: 4)
                    if fills, let channel = controller.info?.video.channelName, !channel.isEmpty {
                        Text(channel).font(.callout).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
                    }
                    if let chapter = controller.currentChapter {
                        chapterPill(chapter)
                    }
                }
                Spacer(minLength: 16)
                optionsPill
            }
            .padding(.bottom, 8)
            scrubber
        }
        .padding(12)
        .foregroundStyle(.white)
        .buttonStyle(.playerControl)
    }

    // MARK: Full screen

    /// Full screen, like the Mac's own players: one floating glass bar near the bottom with
    /// volume, transport, a few buttons and the timeline. Exit and title are at the top left.
    private func fullScreenControls(volume: Binding<Float>) -> some View {
        VStack(spacing: 0) {
            // In a Space of its own the title is with the window buttons (`PlayerScreen`).
            if needsExitButton { titleRow }
            Spacer()
            VStack(alignment: .leading, spacing: 8) {
                if let chapter = controller.currentChapter {
                    chapterPill(chapter)
                }
                floatingBar(volume: volume)
            }
            .frame(maxWidth: 780)
        }
        .padding(24)
        .foregroundStyle(.white)
        .buttonStyle(.playerControl)
        .clickable()
    }

    /// Over a full screen window, which has no window buttons of ours: the exit button and title,
    /// on the line where a toolbar would have them.
    private var titleRow: some View {
        HStack(spacing: 10) {
            circleButton("arrow.down.right.and.arrow.up.left", label: "Exit Full Screen", shortcut: "Esc", size: 40) {
                appState.setVideoFullscreen(false)
            }
            FullScreenTitle(title: appState.videoTitle, channel: controller.info?.video.channelName ?? "")
            Spacer(minLength: 0)
        }
        .frame(height: 40)
        .onHover { appState.pointerOnFullScreenTitle = $0 }
        .onDisappear { appState.pointerOnFullScreenTitle = false }
        // 6 from the top, against the 24 around the controls: a toolbar's centre line.
        .padding(.top, -18)
    }

    private func floatingBar(volume: Binding<Float>) -> some View {
        VStack(spacing: 10) {
            ZStack {
                transportRow
                HStack(spacing: 4) {
                    Button {
                        volume.wrappedValue = volume.wrappedValue > 0 ? 0 : 1
                    } label: {
                        Image(systemName: volumeIcon(volume.wrappedValue))
                            .symbolSwap(volumeIcon(volume.wrappedValue))
                            .frame(width: 20)
                    }
                    .buttonStyle(BarSymbolStyle())
                    .tooltip(volume.wrappedValue > 0 ? "Mute" : "Unmute")
                    SlimSlider(label: "Volume", value: Binding(
                        get: { Double(volume.wrappedValue) },
                        set: { volume.wrappedValue = Float($0) }
                    ), range: 0...1)
                    .frame(width: 80)
                    Spacer()
                    fullScreenButtons
                }
                .font(.system(size: 14, weight: .medium))
            }
            .frame(height: 36)
            scrubber
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .glassBackground(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        // A click that misses a button on the bar is not a click on the video.
        .contentShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .onTapGesture {}
    }

    private var transportRow: some View {
        // No gaps between them: each takes the room up to its neighbour.
        HStack(spacing: 0) {
            if nextPreviousButtons {
                barButton("backward.end.fill", "Previous Video", shortcut: "⇧⌘←") { controller.playPreviousVideo() }
                    .disabled(!controller.canPlayPrevious)
            }
            if showsFrameStep {
                barButton("backward.frame.fill", "Previous Frame") { controller.stepFrame(forward: false) }
                    .transition(.scale.combined(with: .opacity))
            }
            barButton("gobackward.\(skipSeconds)", "Back \(skipSeconds) Seconds", shortcut: "⌘←", size: 20) { controller.skipBack() }
            barButton(playSymbol, playLabel, shortcut: "⌘P", size: 26) { controller.togglePlayPause() }
                .overlay {
                    if controller.isBuffering { ProgressView().controlSize(.small).allowsHitTesting(false) }
                }
            barButton("goforward.\(skipSeconds)", "Forward \(skipSeconds) Seconds", shortcut: "⌘→", size: 20) { controller.skipForward() }
            if showsFrameStep {
                barButton("forward.frame.fill", "Next Frame") { controller.stepFrame(forward: true) }
                    .transition(.scale.combined(with: .opacity))
            }
            if nextPreviousButtons {
                barButton("forward.end.fill", "Next Video", shortcut: "⇧⌘→") { controller.playNextVideo() }
                    .disabled(!controller.canPlayNext)
            }
        }
        // Previous and Next slide as the frame buttons come and go; Play stays in the middle.
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: showsFrameStep)
    }

    private func barButton(_ symbol: String, _ label: String, shortcut: String? = nil, size: CGFloat = 16,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .symbolSwap(symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 50, height: 36)
                .contentShape(Rectangle())
        }
        .tooltip(label, shortcut: shortcut)
    }

    /// Panels and settings. Android's other top bar buttons are in the More menu.
    private var fullScreenButtons: some View {
        HStack(spacing: 0) {
            if captionsButton, !controller.captionTracks.isEmpty { captionsToggle }
            if commentsButton, let openComments {
                IconButton("Comments", systemImage: "text.bubble", action: openComments)
            }
            if hasLiveChat, let openPanel {
                IconButton("Live Chat", systemImage: "bubble.left.and.bubble.right") { openPanel(.liveChat) }
            }
            if controller.queue.isVisible, let openPanel {
                IconButton("Playlist queue", systemImage: "list.triangle") { openPanel(.queue) }
            }
            if sleepTimerButton {
                Button { openSettings(.sleepTimer, fromMoon: true) } label: {
                    Image(systemName: controller.sleepTimer == nil ? "moon.zzz" : "moon.zzz.fill")
                        .symbolSwap(controller.sleepTimer == nil ? "moon.zzz" : "moon.zzz.fill")
                }
                .tooltip("Sleep Timer")
                .popover(isPresented: settingsShown(fromMoon: true)) { settingsPopover }
            }
            PlayOnButton(popup: popup)
            if castButton || airPlayButton { castToTVButton }
            IconButton("Player Settings", systemImage: "gearshape") { openSettings(.main) }
                .popover(isPresented: settingsShown(fromMoon: false)) { settingsPopover }
            fullScreenMoreMenu
        }
        // A click just beside a small symbol used to go to the video behind the bar.
        .buttonStyle(BarSymbolStyle())
    }

    private func openListeningWindow() {
        ListeningWindow.shared.open(player: controller, appState: appState)
    }

    private var fullScreenMoreMenu: some View {
        Menu {
            if let openPanel {
                Button("Description") { openPanel(.description) }
                if !controller.chapters.isEmpty { Button("Chapters") { openPanel(.chapters) } }
                if !controller.captionTracks.isEmpty { Button("Transcript") { openPanel(.transcript) } }
                Divider()
            }
            Picker("Resize", selection: $resizeMode) {
                ForEach(Array(Self.resizeLabels.enumerated()), id: \.offset) { Text($0.element).tag($0.offset) }
            }
            .pickerStyle(.inline)
            Divider()
            if pipButton || controller.isPictureInPictureActive {
                Button(controller.isPictureInPictureActive ? "Exit Picture in Picture" : "Picture in Picture") {
                    // The page's picture floats, so full screen leaves first.
                    if controller.isPictureInPictureActive {
                        controller.togglePictureInPicture()
                    } else {
                        appState.leaveFullScreen { controller.togglePictureInPicture() }
                    }
                }
            }
            Button("Play in Background", systemImage: "headphones") { openListeningWindow() }
            if autoplayButton {
                Toggle("Autoplay", isOn: Binding(get: { controller.autoplay }, set: { controller.autoplay = $0 }))
                    .disabled(controller.isLooping)
            }
            if sponsorBlockEnabled, sponsorBlockButton, !controller.sponsorSegments.isEmpty {
                Toggle("SponsorBlock for This Video", isOn: Binding(
                    get: { !controller.isSponsorBlockOffForVideo },
                    set: { _ in controller.toggleSponsorBlockForVideo() }
                ))
            }
            if submitButton, let info = controller.info, !info.isLive {
                Button("Submit SponsorBlock Segment…") { showsSubmit = true }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .tooltip("More")
        .popover(isPresented: $showsSubmit) { SponsorSubmitView { showsSubmit = false }.modifier(popup) }
    }

    // MARK: Pieces

    /// Soft dark fades at the top and bottom, like the Apple TV app, so the
    /// white title and controls stay readable over bright video.
    @ViewBuilder
    private var scrim: some View {
        // Full screen may have a panel beside the player, where a band across the player would
        // stop in a hard edge. The bar has its own glass, so only the title is shaded, fading out
        // well before the player ends.
        if isPlayerScreen {
            EllipticalGradient(colors: [.black.opacity(0.45), .clear], center: .topLeading,
                               startRadiusFraction: 0, endRadiusFraction: 1)
                .frame(width: 800, height: 200)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            bands
        }
    }

    private var bands: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 90)
            Spacer()
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                .frame(height: 140)
        }
    }

    private var topLeftPill: some View {
        HStack(spacing: 0) {
            // While the video floats, the button to bring it back is always there.
            if pipButton || controller.isPictureInPictureActive {
                IconButton(controller.isPictureInPictureActive ? "Exit Picture in Picture" : "Picture in Picture",
                           systemImage: controller.isPictureInPictureActive ? "pip.exit" : "pip.enter") {
                    controller.togglePictureInPicture()
                }
            }
            if submitButton, let info = controller.info, !info.isLive {
                IconButton("Submit SponsorBlock Segment", systemImage: "square.and.arrow.up.on.square") { showsSubmit = true }
                    .popover(isPresented: $showsSubmit) { SponsorSubmitView { showsSubmit = false }.modifier(popup) }
            }
            if fills {
                IconButton("Resize: \(Self.resizeLabels[resizeMode])", systemImage: Self.resizeSymbols[resizeMode]) {
                    resizeMode = (resizeMode + 1) % 3
                }
            }
            PlayOnButton(popup: popup)
            if castButton || airPlayButton { castToTVButton }
            IconButton(appState.isTheaterMode ? "Exit Theater Mode" : "Theater Mode",
                       systemImage: appState.isTheaterMode ? "rectangle.inset.filled.and.person.filled" : "rectangle.inset.filled") {
                appState.isTheaterMode.toggle()
            }
            IconButton(appState.isVideoFullscreen ? "Exit Full Screen" : "Full Screen",
                       systemImage: appState.isVideoFullscreen ? "arrow.down.right.and.arrow.up.left"
                           : "arrow.up.left.and.arrow.down.right") {
                appState.setVideoFullscreen(!appState.isVideoFullscreen)
            }
        }
        .font(.system(size: 13, weight: .medium))
        .buttonPill()
        .clickable()
    }

    private static let resizeLabels = ["Fit", "Fill", "Zoom"]
    private static let resizeSymbols = ["aspectratio", "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left", "plus.magnifyingglass"]

    /// Android's thin bar along the bottom while the controls are hidden.
    private var idleProgress: some View {
        VStack {
            Spacer()
            GeometryReader { geometry in
                let fraction = controller.duration > 0 ? min(controller.currentTime / controller.duration, 1) : 0
                ZStack(alignment: .leading) {
                    Rectangle().fill(.white.opacity(0.25))
                    Rectangle().fill(themeColor).frame(width: geometry.size.width * fraction)
                }
            }
            .frame(height: 3)
            .offset(y: idleProgressBar == "BELOW_VIDEO" ? 3 : 0)
        }
        .opacity(controller.info?.isLive == true || controller.duration <= 0 ? 0 : 1)
        .allowsHitTesting(false)
    }

    private func volumePill(volume: Binding<Float>) -> some View {
        HStack(spacing: 1) {
            SlimSlider(label: "Volume", value: Binding(
                get: { Double(volume.wrappedValue) },
                set: { volume.wrappedValue = Float($0) }
            ), range: 0...1)
            .frame(width: 90)
            Button {
                volume.wrappedValue = volume.wrappedValue > 0 ? 0 : 1
            } label: {
                Image(systemName: volumeIcon(volume.wrappedValue))
                    .symbolSwap(volumeIcon(volume.wrappedValue))
                    .frame(width: 20)
            }
            .tooltip(volume.wrappedValue > 0 ? "Mute" : "Unmute")
        }
        .font(.system(size: 13, weight: .medium))
        .padding(.leading, 7)
        .buttonPill()
        .clickable()
    }

    private var playSymbol: String {
        controller.hasEnded ? "arrow.counterclockwise" : controller.isPlaying ? "pause.fill" : "play.fill"
    }

    private var playLabel: String {
        controller.hasEnded ? "Replay" : controller.isPlaying ? "Pause" : "Play"
    }

    /// The arrows only make sense on a paused picture, as on Android.
    private var showsFrameStep: Bool { frameStepButtons && controller.canStepFrames }

    private var centerButtons: some View {
        GeometryReader { geometry in
            let layout = rowLayout(in: geometry.size.width)
            HStack(spacing: layout.spacing) {
                if nextPreviousButtons {
                    videoButton("backward.end.fill", label: "Previous Video", shortcut: "⇧⌘←",
                                enabled: controller.canPlayPrevious) { controller.playPreviousVideo() }
                }
                if showsFrameStep { frameStepButton("backward.frame.fill", help: "Previous Frame", forward: false) }
                circleButton("gobackward.\(skipSeconds)", label: "Back \(skipSeconds) Seconds", shortcut: "⌘←", size: 40) { controller.skipBack() }
                circleButton(playSymbol, label: playLabel, shortcut: "⌘P", size: 60) {
                    controller.togglePlayPause()
                }
                .overlay {
                    if controller.isBuffering {
                        ProgressView().controlSize(.large).allowsHitTesting(false)
                    }
                }
                circleButton("goforward.\(skipSeconds)", label: "Forward \(skipSeconds) Seconds", shortcut: "⌘→", size: 40) { controller.skipForward() }
                if showsFrameStep { frameStepButton("forward.frame.fill", help: "Next Frame", forward: true) }
                if nextPreviousButtons {
                    videoButton("forward.end.fill", label: "Next Video", shortcut: "⇧⌘→",
                                enabled: controller.canPlayNext) { controller.playNextVideo() }
                }
            }
            .fixedSize()
            .scaleEffect(layout.scale)
            .frame(width: geometry.size.width, height: geometry.size.height)
            .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: showsFrameStep)
        }
        .frame(height: 60)
    }

    /// Android's transportRowLayout: the buttons sit 48 points apart, close up to 12 on a narrow
    /// player, and only then shrink, to no less than 0.7. 8 points stay free at each end.
    private func rowLayout(in width: CGFloat) -> (spacing: CGFloat, scale: CGFloat) {
        var sizes: [CGFloat] = [40, 60, 40]
        if nextPreviousButtons { sizes += [36, 36] }
        // Room is kept for them while playing too, so pausing doesn't move the skip buttons.
        if frameStepButtons { sizes += [32, 32] }
        let available = width - 16
        let content = sizes.reduce(0, +)
        guard available > 0 else { return (48, 1) }
        let gaps = CGFloat(sizes.count - 1)
        let spacing = min(max((available - content) / gaps, 12), 48)
        let needed = content + spacing * gaps
        return (spacing, needed > available ? max(available / needed, 0.7) : 1)
    }

    private func videoButton(_ symbol: String, label: String, shortcut: String, enabled: Bool,
                             action: @escaping () -> Void) -> some View {
        circleButton(symbol, label: label, shortcut: shortcut, size: 36, action: action)
            .disabled(!enabled)
    }

    private func frameStepButton(_ symbol: String, help: String, forward: Bool) -> some View {
        circleButton(symbol, label: help, size: 32) { controller.stepFrame(forward: forward) }
            .transition(.scale.combined(with: .opacity))
    }

    /// The current chapter's name; click it for the list of chapters.
    private func chapterPill(_ chapter: Chapter) -> some View {
        Button {
            if let openPanel { openPanel(.chapters) } else { showsChapters = true }
        } label: {
            HStack(spacing: 4) {
                Text(chapter.title).lineLimit(1)
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.white.opacity(0.7))
            }
            .font(.callout.weight(.medium))
            .frame(maxWidth: 280, alignment: .leading)
            .fixedSize(horizontal: true, vertical: false)
            .pill()
            .contentShape(Capsule())
        }
        .hoverHelp("Chapters")
        .clickable()
        .popover(isPresented: $showsChapters) {
            ChaptersPanel()
                .frame(width: 360, height: 420)
                .modifier(popup)
        }
    }

    private var previewHeight: CGFloat { previewStyle == "FRAME" ? 90 : 64 }

    private var storyboard: Storyboard? {
        guard let info = controller.info, !info.isLive, let spec = info.storyboardSpec else { return nil }
        return Storyboard(spec: spec, duration: controller.duration)
    }

    private var seekBarMarks: [SlimSlider.Mark] {
        guard controller.duration > 0, !controller.isSponsorBlockOffForVideo else { return [] }
        return controller.sponsorSegments.compactMap { segment in
            // A whole-video label sits at [0, 0] and has nothing to paint.
            guard segment.isPoint || segment.end > segment.start else { return nil }
            return SlimSlider.Mark(
                start: segment.start / controller.duration,
                end: segment.isPoint ? segment.start / controller.duration : segment.end / controller.duration,
                color: SponsorCategory.color(segment.category)
            )
        }
    }

    /// The segment under a scrub: the shortest one there, as on Android.
    private func segmentAt(_ time: Double) -> SponsorSegment? {
        controller.sponsorSegments
            .filter { $0.end > $0.start && time >= $0.start && time <= $0.end }
            .min { $0.end - $0.start < $1.end - $1.start }
    }

    private func skipButton(_ segment: SponsorSegment) -> some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                Button { controller.useSkipButton() } label: {
                    HStack(spacing: 6) {
                        if skipButtonStyle != "ICON_ONLY" {
                            Text(skipButtonLabel(segment))
                        }
                        Image(systemName: "forward.end.fill")
                    }
                    .font(.callout.weight(.semibold))
                    .pill()
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .hoverHelp(skipButtonLabel(segment))
                .accessibilityLabel(skipButtonLabel(segment))
                .clickable()
            }
        }
        .padding(.trailing, 16)
        .padding(.bottom, isPlayerScreen ? 170 : 96)
        .foregroundStyle(.white)
    }

    private func skipButtonLabel(_ segment: SponsorSegment) -> String {
        if skipButtonStyle == "COMPACT" { return segment.isPoint ? "Jump" : "Skip" }
        return segment.isPoint ? "Jump to highlight" : "Skip \(SponsorCategory.title(segment.category))"
    }

    private var optionsPill: some View {
        HStack(spacing: 0) {
            // The way to the queue in full screen and theater mode, where the page's card is hidden.
            if fills, controller.queue.isVisible {
                IconButton("Playlist queue", systemImage: "list.triangle") {
                    if let openPanel { openPanel(.queue) } else { showsQueue = true }
                }
                    .popover(isPresented: $showsQueue) { QueuePanel().modifier(popup) }
            }
            // Opens Player Settings' own Quality page, so there is only one such list.
            Button { openSettings(.quality) } label: {
                Text(verbatim: qualityBadge).font(.caption.weight(.semibold))
            }
            .tooltip(controller.playingHeight > 0 ? "Quality: playing \(controller.playingHeight)p" : "Quality")
            if let openPanel {
                if fills, hasLiveChat {
                    IconButton("Live Chat", systemImage: "bubble.left.and.bubble.right") { openPanel(.liveChat) }
                }
            }
            IconButton("Player Settings", systemImage: "gearshape") { openSettings(.main) }

            if captionsButton, !controller.captionTracks.isEmpty { captionsToggle }

            if speedIndicator { speedControl }

            if autoplayButton {
                Button { controller.autoplay.toggle() } label: {
                    Image(systemName: controller.autoplay ? "play.circle.fill" : "play.circle")
                        .symbolSwap(controller.autoplay ? "play.circle.fill" : "play.circle")
                }
                .tooltip(controller.autoplay ? "Turn Autoplay Off" : "Turn Autoplay On")
                .disabled(controller.isLooping)
                .opacity(controller.isLooping ? 0.4 : 1)
            }

            if commentsButton, fills, let openComments {
                IconButton("Comments", systemImage: "text.bubble", action: openComments)
            }

            if sleepTimerButton {
                Button { openSettings(.sleepTimer) } label: {
                    Image(systemName: controller.sleepTimer == nil ? "moon.zzz" : "moon.zzz.fill")
                        .symbolSwap(controller.sleepTimer == nil ? "moon.zzz" : "moon.zzz.fill")
                }
                .tooltip("Sleep Timer")
            }

            if sponsorBlockEnabled, sponsorBlockButton, !controller.sponsorSegments.isEmpty {
                IconButton(controller.isSponsorBlockOffForVideo ? "Turn SponsorBlock on for this video" : "Turn SponsorBlock off for this video",
                           systemImage: controller.isSponsorBlockOffForVideo ? "shield.slash" : "shield.fill") {
                    controller.toggleSponsorBlockForVideo()
                }
            }
        }
        .font(.system(size: 13, weight: .medium))
        .buttonPill()
        .clickable()
        .popover(isPresented: $showsSettings) { settingsPopover }
    }

    private func settingsShown(fromMoon: Bool) -> Binding<Bool> {
        Binding(get: { showsSettings && settingsFromMoon == fromMoon }, set: { showsSettings = $0 })
    }

    private func openSettings(_ page: PlayerSettingsPage, fromMoon: Bool = false) {
        settingsFromMoon = fromMoon
        settingsRoot = page
        settingsPage = page
        showsSettings = true
    }

    /// One button for AirPlay and Android's Cast, filled while a video plays on a TV.
    private var castToTVButton: some View {
        Button { showsCast = true } label: {
            Image(systemName: CastModel.shared.isCasting ? "tv.badge.wifi.fill"
                  : castButton ? "tv.badge.wifi" : "airplayvideo")
        }
        .tooltip(!castButton ? "AirPlay" : airPlayButton ? "AirPlay and Cast to TV" : "Cast to TV")
        // A TV already playing keeps its Stop Casting, whatever the setting says now.
        .popover(isPresented: $showsCast) {
            CastPanel(showsTVs: castButton || CastModel.shared.isCasting) { showsCast = false }.modifier(popup)
        }
    }

    private var popup: PlayerPopup {
        PlayerPopup(fullScreen: isPlayerScreen, theme: appTheme)
    }

    private var settingsPopover: some View {
        PlayerSettingsPanel(page: settingsPage, root: settingsRoot, open: { settingsPage = $0 },
                            close: { showsSettings = false })
            .frame(width: 320)
            .modifier(popup)
    }

    /// Android's CC button turns captions on and off; the list is in Player Settings.
    private var captionsToggle: some View {
        Button {
            let language = Locale.current.language.languageCode?.identifier ?? "en"
            if controller.selectedCaption != nil {
                Task { await controller.selectCaption(nil) }
            } else if let track = controller.captionTracks.first(where: { $0.languageCode.hasPrefix(language) }) {
                Task { await controller.selectCaption(track) }
            } else {
                openSettings(.captions)
            }
        } label: {
            Image(systemName: controller.selectedCaption == nil ? "captions.bubble" : "captions.bubble.fill")
                .symbolSwap(controller.selectedCaption == nil ? "captions.bubble" : "captions.bubble.fill")
        }
        .tooltip(controller.selectedCaption == nil ? "Turn Captions On" : "Turn Captions Off")
    }

    /// Android's quality pill: the name of the quality that's playing.
    private var qualityBadge: String {
        switch controller.playingHeight {
        case 0: "Auto"
        case 2160: "4K"
        case 1440: "QHD"
        case 1080: "FHD"
        case 720: "HD"
        case 480: "SD"
        default: "\(controller.playingHeight)p"
        }
    }

    private var hasLiveChat: Bool {
        liveChatEnabled && (controller.info?.isLive == true ? controller.liveChatToken : controller.chatReplayToken) != nil
    }

    @ViewBuilder
    private var speedControl: some View {
        let label = Group {
            if controller.rate == 1 {
                Image(systemName: "gauge.with.dots.needle.50percent")
            } else {
                Text("\(controller.rate.formatted())×").font(.caption.weight(.semibold))
            }
        }
        Button { openSettings(.speed) } label: { label }
            .tooltip("Playback Speed")
    }

    @ViewBuilder
    private var scrubber: some View {
        if controller.info?.isLive == true {
            // A stream has no length to scrub: the button jumps to what's happening now.
            HStack {
                Button { controller.seekToLive() } label: {
                    HStack(spacing: 6) {
                        Circle().fill(.red).frame(width: 7, height: 7)
                        Text("LIVE").font(.caption.weight(.bold))
                    }
                    .pill()
                    .contentShape(Capsule())
                }
                .tooltip("Jump to Live")
                .clickable()
                Spacer()
            }
        } else {
            seekBar
        }
    }

    /// The peak's name is shown with the chapter while scrubbing through it.
    private func scrubTitle(at time: Double) -> String? {
        let peak = controller.heatmap.flatMap { map in
            map.peak?.contains(time) == true && !map.peakLabel.isEmpty ? map.peakLabel : nil
        }
        let parts = [Chapter.current(in: controller.chapters, at: time)?.title, peak].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Android's order from the bar up: the preview pictures, then the time and chapter.
    private func scrubPreview(at time: Double, fraction: Double) -> some View {
        let storyboard = storyboard
        return ZStack(alignment: .top) {
            ScrubReadout(time: time, chapter: scrubTitle(at: time), segment: segmentAt(time), fraction: fraction)
                .offset(y: storyboard == nil ? -36 : -(previewHeight + 44))
            if let storyboard {
                ScrubPreview(storyboard: storyboard, time: time, fraction: fraction, style: previewStyle)
                    .offset(y: -(previewHeight + 12))
            }
        }
        // Above the taller bar.
        .offset(y: showsGraph ? -Self.graphRoom : 0)
        .allowsHitTesting(false)
    }

    /// The most replayed curve is showing: this video has one and you're on the bar.
    private var showsGraph: Bool {
        controller.heatmap != nil && controller.duration > 0 && (isScrubbing || pointerOnBar)
    }

    private static let graphRoom: CGFloat = 22

    private var seekBar: some View {
        HStack(spacing: 10) {
            Text(Video.format(seconds: controller.currentTime) ?? "0:00")
            SlimSlider(
                label: "Position",
                value: Binding(get: { controller.currentTime }, set: { controller.seek(to: $0) }),
                range: 0...max(controller.duration, 1),
                gaps: controller.duration > 0 ? controller.chapters.map { $0.start / controller.duration } : [],
                marks: seekBarMarks,
                buffered: controller.bufferedTime / max(controller.duration, 1),
                // Full screen stays white, like macOS's own player.
                activeColor: isPlayerScreen ? nil : themeColor,
                onEditingChanged: { isScrubbing = $0; controller.isScrubbing = $0; showControls() }
            )
            .overlay {
                GeometryReader { geometry in
                    if controller.duration > 0 {
                        ForEach(controller.commentMarks.filter { Double($0) <= controller.duration }, id: \.self) { second in
                            Circle()
                                .fill(.white)
                                .frame(width: 4, height: 4)
                                .position(x: geometry.size.width * Double(second) / controller.duration, y: 0)
                        }
                    }
                }
                .allowsHitTesting(false)
            }
            .background(alignment: .top) {
                // Only while you're on the bar, as Android draws it only during a scrub. It rests
                // on the track, 5 points down; the bar's glass grows to hold it.
                if showsGraph, let heatmap = controller.heatmap {
                    HeatmapCurve(heatmap: heatmap, duration: controller.duration,
                                 played: controller.currentTime / controller.duration)
                        .frame(height: 28)
                        .offset(y: -23)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .top) {
                if isScrubbing {
                    scrubPreview(at: controller.currentTime,
                                 fraction: controller.currentTime / max(controller.duration, 1))
                }
            }
            // Pointing at the bar shows what's there without going to it.
            .modifier(ScrubHover(duration: controller.duration, dragging: isScrubbing,
                                 headroom: Self.graphRoom) { time, fraction in
                scrubPreview(at: time, fraction: fraction)
            } hovering: { over in
                pointerOnBar = over
                if !over { showControls() }
            })
            Button { showsRemaining.toggle() } label: {
                Text(showsRemaining
                     ? "-" + (Video.format(seconds: max(controller.duration - controller.currentTime, 0)) ?? "0:00")
                     : Video.format(seconds: controller.duration) ?? "0:00")
                    .padding(8)
                    .contentShape(Rectangle())
            }
            .tooltip(showsRemaining ? "Show Length" : "Show Time Left")
            .clickable()
            .padding(-8)
        }
        .font(.caption.monospacedDigit().weight(.medium))
        .foregroundStyle(.white.opacity(0.85))
        // Room above the track, so the bar grows upwards and the track stays under the pointer.
        .padding(.top, showsGraph ? Self.graphRoom : 0)
        .modifier(SeekRowSurface(bare: isPlayerScreen))
    }

    private func circleButton(_ symbol: String, label: String, shortcut: String? = nil, size: CGFloat,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .symbolSwap(symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .frame(width: size, height: size)
                .glassBackground(in: Circle(), interactive: true)
                .evenRim()
                .contentShape(Circle())
        }
        .tooltip(label, shortcut: shortcut)
        .clickable()
    }

    // MARK: Behaviour

    /// Shows the controls, then hides them after 2.5 seconds without mouse
    /// movement, but only while playing and not scrubbing.
    private func showControls() {
        isVisible = true
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled, controller.isPlaying, !isScrubbing, !pointerOnBar, !appState.pointerOnFullScreenTitle, !showsQueue, !showsChapters, !showsSubmit, !showsSettings, !showsCast, !menuOpen, !playOn.isPanelShown else { return }
            isVisible = false
            NSCursor.setHiddenUntilMouseMoves(true)
        }
    }

    private func volumeIcon(_ volume: Float) -> String {
        switch volume {
        case 0: "speaker.slash.fill"
        case ..<0.34: "speaker.wave.1.fill"
        case ..<0.67: "speaker.wave.2.fill"
        default: "speaker.wave.3.fill"
        }
    }

    private func rateLabel(_ rate: Float) -> String {
        rate == 1 ? "Normal" : "\(rate.formatted())×"
    }
}

extension View {
    /// Glass edges a round button darker at the sides than top and bottom, so it looks wider
    /// than it is tall. A faint ring all the way round keeps it looking like a circle.
    func evenRim() -> some View {
        overlay { Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1).allowsHitTesting(false) }
    }

    /// The rounded capsule used for the corner controls.
    func pill() -> some View {
        padding(.horizontal, 12)
            .padding(.vertical, 8)
            .glassBackground(in: Capsule())
    }

    /// A capsule of buttons, drawn like `pill()`. Every button takes the capsule's full height and
    /// half the room to each neighbour, so the whole shape answers to the pointer.
    func buttonPill() -> some View {
        buttonStyle(PillButtonStyle())
            .padding(.horizontal, 5)
            .glassBackground(in: Capsule())
            // The ends of the capsule are not the video.
            .contentShape(Capsule())
            .onTapGesture {}
    }

    /// Liquid Glass on macOS 26 and later, a translucent material before that.
    /// `#available` checks the OS at run time, so one build works on both.
    @ViewBuilder
    func glassBackground(in shape: some Shape, interactive: Bool = false) -> some View {
        if #available(macOS 26, *) {
            // A light dark tint keeps the white icons readable over bright
            // frames (sky, snow) without losing the glass look.
            let glass = Glass.regular.tint(.black.opacity(0.22))
            glassEffect(interactive ? glass.interactive() : glass, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
        }
    }
}

/// What pops up from the player's controls: in the app's own theme, though the controls are
/// always dark, and dark in full screen like the menus beside it.
struct PlayerPopup: ViewModifier {
    let fullScreen: Bool
    let theme: ColorScheme

    func body(content: Content) -> some View {
        // The pop-up inherits the controls' dark scheme and white text, so both are set again.
        // `Color.primary` and not `.primary`, which would mean the inherited white.
        // No background of our own: the pop-up is already the system's glass, and a material
        // behind the content put a second, heavier blur over it.
        content
            // Not the style of the group of buttons it hangs from.
            .buttonStyle(.plain)
            .modifier(EscapeClosesPopup())
            .environment(\.colorScheme, fullScreen ? .dark : theme)
            .foregroundStyle(Color.primary)
    }
}

/// The player's pop-ups that are open. One may not have the keyboard, and then Esc reaches the
/// player's window, where it would leave full screen instead.
@MainActor
enum OpenPopups {
    fileprivate static var closers: [(id: UUID, close: () -> Void)] = []

    /// Closes the newest pop-up; false if there is none.
    static func closeNewest() -> Bool {
        guard let newest = closers.popLast() else { return false }
        newest.close()
        return true
    }
}

private struct EscapeClosesPopup: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear {
                let dismiss = dismiss
                OpenPopups.closers.append((id, { dismiss() }))
            }
            .onDisappear { OpenPopups.closers.removeAll { $0.id == id } }
    }
}

/// A button inside `buttonPill()`. The tooltip and pointer cover what this covers.
private struct PillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 7)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
            .modifier(PressResponse(pressed: configuration.isPressed))
    }
}

/// A symbol in the full screen bar, clickable over a square as big as the transport buttons'.
private struct BarSymbolStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .frame(minWidth: 32, minHeight: 36)
            .contentShape(Rectangle())
            .modifier(PressResponse(pressed: configuration.isPressed))
    }
}

/// The timeline's own glass capsule, left off inside the full screen bar.
private struct SeekRowSurface: ViewModifier {
    let bare: Bool

    func body(content: Content) -> some View {
        if bare {
            content
        } else {
            content
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                // A capsule at its usual height, and still the same corners when taller.
                .glassBackground(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .onTapGesture {}
        }
    }
}

/// The preview and a lighter fill under the pointer. Where the pointer is lives here, so that
/// moving it redraws this and not the whole player.
private struct ScrubHover<Preview: View>: ViewModifier {
    let duration: Double
    let dragging: Bool
    /// How much further up still counts as on the bar, once it does.
    let headroom: CGFloat
    @ViewBuilder let preview: (_ time: Double, _ fraction: Double) -> Preview
    let hovering: (Bool) -> Void
    @State private var fraction: Double?
    @State private var width: CGFloat = 0

    /// The slider takes clicks this far above and below the height it lays out at.
    private static var slack: CGFloat { 7 }
    private var reach: CGFloat { Self.slack + (fraction == nil ? 0 : headroom) }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay(alignment: .leading) {
                if let fraction, !dragging {
                    Capsule().fill(.white.opacity(0.35))
                        .frame(width: width * fraction, height: 4)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .top) {
                if let fraction, !dragging, duration > 0 { preview(duration * fraction, fraction) }
            }
            // Pointing at the bar makes it grow, which can carry the track a little away from
            // a still pointer. So the room that counts grows upwards once you're on it, or the
            // bar would lose the pointer, shrink, find it again, and so on.
            .padding(.top, reach)
            .padding(.bottom, Self.slack)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    if fraction == nil { hovering(true) }
                    fraction = min(max(point.x / max(width, 1), 0), 1)
                case .ended:
                    fraction = nil
                    hovering(false)
                }
            }
            .padding(.top, -reach)
            .padding(.bottom, -Self.slack)
            // Gone with the controls while the pointer was on it, as for a live stream taking over.
            .onDisappear {
                if fraction != nil { hovering(false) }
                fraction = nil
            }
    }
}

/// A thin track with a knob, used for the scrubber and volume.
/// macOS's standard `Slider` is taller and doesn't suit an overlay on video.
struct SlimSlider: View {
    /// What VoiceOver calls it.
    let label: String
    @Binding var value: Double
    var range: ClosedRange<Double>
    /// Fractions of the track where a small gap marks a new chapter.
    var gaps: [Double] = []
    /// Colored stretches of the track (SponsorBlock segments), as fractions.
    var marks: [Mark] = []
    /// How much of the track has loaded, as a fraction.
    var buffered: Double = 0
    /// White on the player; the mini player's follows light and dark.
    var color: Color = .white
    /// The played part and the knob, where they aren't the track's colour.
    var activeColor: Color?
    var trackOpacity: Double = 0.25
    var fillOpacity: Double = 1
    var knobOnHoverOnly = false

    struct Mark {
        let start: Double
        let end: Double
        let color: Color
    }

    var onEditingChanged: (Bool) -> Void = { _ in }

    @State private var isHovering = false
    @State private var isDragging = false

    private var percentage: String {
        let span = range.upperBound - range.lowerBound
        return span > 0 ? ((value - range.lowerBound) / span).formatted(.percent.precision(.fractionLength(0))) : ""
    }

    var body: some View {
        GeometryReader { geometry in
            let span = range.upperBound - range.lowerBound
            let fraction = span > 0 ? min(max((value - range.lowerBound) / span, 0), 1) : 0
            let knob: CGFloat = isHovering || isDragging ? 12 : 8

            ZStack(alignment: .leading) {
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(trackOpacity))
                    Capsule().fill(color.opacity(0.3))
                        .frame(width: geometry.size.width * min(max(buffered, 0), 1))
                    Capsule().fill((activeColor ?? color).opacity(fillOpacity)).frame(width: geometry.size.width * fraction)
                    ForEach(marks.indices, id: \.self) { index in
                        let mark = marks[index]
                        // A highlight is a single moment, drawn as a small tick.
                        Rectangle()
                            .fill(mark.color.opacity(0.78))
                            .frame(width: max(geometry.size.width * (mark.end - mark.start), 3))
                            .offset(x: geometry.size.width * mark.start)
                    }
                }
                .frame(height: 4)
                .mask(SegmentedTrack(fractions: gaps))
                Circle()
                    .fill(activeColor ?? color)
                    .opacity(!knobOnHoverOnly || isHovering || isDragging ? 1 : 0)
                    .frame(width: knob, height: knob)
                    .offset(x: geometry.size.width * fraction - knob / 2)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        if !isDragging { isDragging = true; onEditingChanged(true) }
                        let x = min(max(drag.location.x / max(geometry.size.width, 1), 0), 1)
                        value = range.lowerBound + x * span
                    }
                    .onEnded { _ in
                        isDragging = false
                        onEditingChanged(false)
                    }
            )
        }
        // Takes clicks over twice the height it takes up.
        .frame(height: 28)
        .padding(.vertical, -7)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(percentage)
        .accessibilityAdjustableAction { direction in
            let step = (range.upperBound - range.lowerBound) / 20
            value = min(max(value + (direction == .increment ? step : -step), range.lowerBound), range.upperBound)
        }
        .onHover { isHovering = $0 }
        .animation(.easeOut(duration: 0.12), value: isHovering || isDragging)
    }
}

/// Calls `onMove` whenever the mouse moves or enters over this view.
/// SwiftUI's `onContinuousHover` stops firing over the video once the
/// controls hide, so this uses an AppKit tracking area instead.
struct MouseMoveTracker: NSViewRepresentable {
    let onMove: () -> Void
    var onExit: () -> Void = {}

    func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView()
        view.onMove = onMove
        view.onExit = onExit
        return view
    }

    func updateNSView(_ view: TrackingView, context: Context) {
        view.onMove = onMove
        view.onExit = onExit
    }

    final class TrackingView: NSView {
        var onMove: () -> Void = {}
        var onExit: () -> Void = {}

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(
                rect: .zero,
                options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                owner: self
            ))
        }

        override func mouseMoved(with event: NSEvent) { onMove() }
        override func mouseEntered(with event: NSEvent) { onMove() }
        override func mouseExited(with event: NSEvent) { onExit() }
        // Let clicks pass through to the SwiftUI views on top.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// Android's "most replayed" curve: brighter where it's been played past, and easing brighter
/// still over the stretch YouTube labels.
struct HeatmapCurve: View {
    let heatmap: Heatmap
    let duration: Double
    /// How far the video is, 0 to 1.
    let played: Double

    var body: some View {
        Canvas { context, size in
            guard let first = heatmap.points.first, let last = heatmap.points.last, duration > 0 else { return }
            func point(_ at: Heatmap.Point) -> CGPoint {
                CGPoint(x: min(max(at.seconds / duration, 0), 1) * size.width,
                        y: size.height - min(max(at.intensity, 0.1), 1) * size.height)
            }
            // Smooth through the midpoints between samples.
            var top = Path()
            top.move(to: CGPoint(x: 0, y: point(first).y))
            var previous = point(first)
            for sample in heatmap.points.dropFirst() {
                let current = point(sample)
                top.addQuadCurve(to: CGPoint(x: (previous.x + current.x) / 2, y: (previous.y + current.y) / 2),
                                 control: previous)
                previous = current
            }
            top.addLine(to: CGPoint(x: size.width, y: point(last).y))
            var area = top
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()

            context.fill(area, with: .color(.white.opacity(0.2)))
            var past = context
            past.clip(to: Path(CGRect(x: 0, y: 0, width: size.width * min(max(played, 0), 1), height: size.height)))
            past.fill(area, with: .color(.white.opacity(0.25)))
            if let peak = heatmap.peak {
                let left = min(max(peak.lowerBound / duration, 0), 1)
                let right = min(max(peak.upperBound / duration, left), 1)
                let soft = 0.04
                let stops: [Gradient.Stop] = [
                    .init(color: .clear, location: max(left - soft, 0)),
                    .init(color: .white.opacity(0.4), location: (left + right) / 2),
                    .init(color: .clear, location: min(right + soft, 1)),
                ]
                context.fill(area, with: .linearGradient(Gradient(stops: stops), startPoint: .zero,
                                                         endPoint: CGPoint(x: size.width, y: 0)))
            }
            context.stroke(top, with: .color(.white.opacity(0.4)), lineWidth: 0.75)
        }
    }
}
