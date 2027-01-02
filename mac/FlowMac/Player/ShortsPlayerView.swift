import SwiftUI
import FlowCore
import os

/// Which Shorts to show and which one to start on.
struct ShortsSelection: Hashable {
    let shorts: [Video]
    let index: Int
    /// From the Subscriptions shelf, which reads on through older subscription Shorts.
    var fromSubscriptions = false
    /// One Short to start from, with the feed after it whatever the queue setting says.
    var seeded = false
}

/// Where more Shorts come from when you near the end of the list. Only the Shorts feed has one.
struct ShortsSource {
    var continuation: String?
    var load: (String?) async throws -> (shorts: [Video], continuation: String?)
}

/// A vertical Shorts player like Flow on Android: one Short fills the height, and you scroll
/// or swipe up and down between them. Leaving the page stops playback.
///
/// Keys: ↑ ↓ change Short, ← → skip, Space or K plays and pauses (hold for 2x), 0–9 jump.
struct ShortsPlayerView: View {
    /// Android's "Ambient mode", off by default.
    @AppStorage("videoAmbientModeEnabled") private var ambientMode = false
    let selection: ShortsSelection

    @Environment(PlayerController.self) private var controller
    @Environment(LibraryModel.self) private var library
    @Environment(AppState.self) private var appState
    @AppStorage("shortsPlaybackMode") private var mode = ShortsPlaybackMode.loop.rawValue
    @AppStorage("shortsAutoScrollSeconds") private var autoScrollSeconds = 10
    @AppStorage("skipSeconds", store: .standard) private var skipSeconds = 10
    /// Android's "Continue with recommendations": the feed takes over when a shelf runs out.
    @AppStorage("shortsQueueContinuesIntoFeed") private var continueIntoFeed = true
    @AppStorage("shortsContentEnabled") private var shortsEnabled = true
    @State private var hasJoinedFeed = false
    @State private var shorts: [Video]
    @State private var source: ShortsSource?
    @State private var isLoadingMore = false
    /// What's been read about each Short, by id.
    @State private var details: [String: ShortInfo] = [:]
    @State private var currentID: String?
    @State private var panel: ShortsPanel.Kind?
    /// The whole page's, Shorts and panel together.
    @State private var pageSize = CGSize.zero

    /// The panel gives up width before the Short does: the Short stays the size its height allows,
    /// with its buttons beside it (see `ShortPage`). Down to 260, under which comments are a
    /// narrow strip to read; only then is the Short made smaller.
    private var panelWidth: CGFloat {
        let short = (pageSize.height - 32) * 9 / 16
        // 96 is the buttons' room, and 12 the panel's margin.
        return min(360, max(260, pageSize.width - short - 96 - 12))
    }
    @State private var isBoosting = false
    @State private var slide = SlideMeter()
    private static let log = Logger(subsystem: "io.github.aedev.flow.mac", category: "shorts")
    @State private var pageID = UUID()
    /// Set once this page has had the player.
    @State private var hasClaimed = false
    /// Another tab has taken the player since.
    private var isAway: Bool { hasClaimed && controller.pageOwner != appState.tabID }
    /// Keyboard focus, so the keys reach this page without a click first.
    @FocusState private var isFocused: Bool
    /// Under another page or a video. It stays alive there, so it has to let go of the player.
    @Environment(\.isPageHidden) private var isPageHidden
    private var isUnder: Bool { isPageHidden || appState.openedVideo != nil }

    init(selection: ShortsSelection, source: ShortsSource? = nil) {
        self.selection = selection
        _shorts = State(initialValue: selection.shorts)
        _source = State(initialValue: source)
        _currentID = State(initialValue: selection.shorts[safe: selection.index]?.id)
    }

    var body: some View {
        HStack(spacing: 0) {
            reel
                .overlay(alignment: .trailing) { rail }
            if let panel, let short = currentShort {
                // The id is inside, so the next Short swaps the contents without sliding the panel.
                ZStack {
                    ShortsPanel(kind: panel, short: short, info: details[short.id]) { self.panel = nil }
                        .id("\(short.id) \(panel.rawValue)")
                }
                .frame(width: panelWidth)
                .padding([.vertical, .trailing], 12)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { pageSize = $0 }
        // For comparing only: launched with `-shortsPanelSlide off`, the panel appears without
        // sliding, which tells a freeze as it opens from the cost of each step of the slide.
        .animation(UserDefaults.standard.string(forKey: "shortsPanelSlide") == "off" ? nil : .snappy, value: panel)
        .onChange(of: panel) { slide.asked() }
        .background(ClickTrace(panel: panel?.rawValue))
        // Shades what passes under, so the title reads over any picture. Across the whole page:
        // on the Shorts alone it stopped in a hard edge at an open panel.
        .overlay {
            GeometryReader { space in
                // Gone by where a panel starts.
                LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: space.safeAreaInsets.top + 12)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .ignoresSafeArea(.container, edges: .top)
            }
            .allowsHitTesting(false)
        }
        // One glow for the whole page, not one for each Short: up behind the title bar, and
        // behind the side panel so it shows around it.
        .background {
            ZStack {
                Color.black
                if ambientMode { AmbientPicture().opacity(0.6) }
            }
            .ignoresSafeArea(.container, edges: .top)
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { move(by: -1); return .handled }
        .onKeyPress(.downArrow) { move(by: 1); return .handled }
        .onKeyPress(.leftArrow) { controller.skip(by: -Double(skipSeconds)); return .handled }
        .onKeyPress(.rightArrow) { controller.skip(by: Double(skipSeconds)); return .handled }
        .onKeyPress(keys: [.space, "k"], phases: .all) { press in
            if press.phase == .down {
                Self.log.notice("space on Shorts, panel \(panel?.rawValue ?? "none", privacy: .public)")
            }
            switch press.phase {
            case .repeat:
                if !isBoosting { boost(true) }
            case .up:
                if isBoosting { boost(false) } else { controller.togglePlayPause() }
            default:
                break
            }
            return .handled
        }
        .onKeyPress(characters: .decimalDigits) { press in
            guard let tenth = Int(press.characters), controller.duration > 0 else { return .ignored }
            controller.seek(to: controller.duration * Double(tenth) / 10)
            return .handled
        }
        // The window's title follows the app's theme, black over this dark page in light mode,
        // so the page draws its own and the window's is left empty. It mustn't be removed: it's
        // what holds the page's buttons at the right edge.
        .pageTitle("")
        .toolbarBackgroundVisibility(isPageHidden ? .automatic : .hidden, for: .windowToolbar)
        .pageToolbar {
            ToolbarItem(placement: .navigation) {
                Text("Shorts")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.leading, 6)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        // The Saved comments page asked for this Short's.
        .onChange(of: appState.savedCommentsRequest, initial: true) {
            if let currentID, appState.savedCommentsRequest == currentID { panel = .comments }
        }
        .task(id: currentID) { await playCurrent() }
        .task(id: currentID) { await recordShown() }
        // In a view of its own: reading the time here would redraw the page four times a second,
        // and a redrawn More menu loses its submenus.
        .background(DwellWatch(currentID: currentID))
        .task(id: "\(currentID ?? "") \(mode) \(autoScrollSeconds)") { await advanceOnTimer() }
        .onChange(of: controller.shortLoopCount) {
            if !isAway, mode == ShortsPlaybackMode.autoNext.rawValue, panel == nil, !controller.isPictureInPictureActive {
                move(by: 1)
            }
        }
        .task { readOnThroughSubscriptions() }
        .onAppear { if !isUnder, !isAway { takeOver() } }
        // Back from the search field: the keys are the Short's again.
        .onChange(of: appState.shortsKeysRequest) {
            guard !isUnder else { return }
            isFocused = false
            Task { isFocused = true }
        }
        // Another tab took the player: stop counting as on screen until asked back.
        .onChange(of: isAway) { _, away in
            if away {
                isFocused = false
                isBoosting = false
                controller.setPage(pageID, visible: false)
            }
        }
        // A video or page opened from here lies over the Shorts, which stay in place underneath.
        .onChange(of: isUnder) { _, under in
            if under {
                handOver()
                // Behind a page there's no video to take the player over, so stop as on leaving.
                if appState.openedVideo == nil { stopShorts() }
            } else {
                takeOver()
                Task { await playCurrent() }
            }
        }
        .onDisappear {
            handOver()
            stopShorts()
            // Back on this page later, it takes the player again.
            hasClaimed = false
        }
    }

    /// Shorts don't continue in the mini player. Another page may already be playing something else.
    private func stopShorts() {
        if controller.pageOwner == appState.tabID, let id = controller.requestedID,
           shorts.contains(where: { $0.id == id }) {
            controller.leaveShorts()
        }
    }

    /// The scrolling Shorts, which rest below the title bar and pass under it.
    private var reel: some View {
        GeometryReader { outer in
            // The title bar's height is part of each Short's page, not a safe area or a margin the
            // scroll view has to allow for: re-placing its Short after a change of size (the
            // comments opening), it counted a safe area twice and stopped that much low.
            let titleBar = outer.safeAreaInsets.top
            pages(titleBar: titleBar)
                .ignoresSafeArea(.container, edges: .top)
                .overlay { playHereButton }
        }
    }

    @ViewBuilder
    private var playHereButton: some View {
        if isAway {
            Button("Play Here", systemImage: "play.fill") {
                takeOver()
                Task { await playCurrent() }
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.extraLarge)
        }
    }

    private func pages(titleBar: CGFloat) -> some View {
        GeometryReader { geometry in
            let size = CGSize(width: geometry.size.width, height: max(geometry.size.height - titleBar, 0))
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(spacing: 0) {
                        ForEach(shorts) { short in
                            ShortPage(
                                video: video(for: short),
                                info: details[short.id],
                                isActive: short.id == currentID && !isAway,
                                isBoosting: isBoosting,
                                size: size,
                                like: { likeOnly(video(for: short)) },
                                boost: boost,
                                showDescription: { panel = .description }
                            )
                            .padding(.top, titleBar)
                            .id(short.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                // Snap to each Short's own top edge, not by the scroll view's height.
                .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
                .contentMargins(.vertical, 0, for: .scrollContent)
                .scrollPosition(id: $currentID)
                .scrollIndicators(.hidden)
                // The shade above does this job; the system's needs a safe area.
                .scrollEdgeEffectHidden(true, for: .top)
                // Stay lined up on this Short when the window, sidebar or panel changes the size.
                .onChange(of: geometry.size.width) { slide.step() }
                .onChange(of: geometry.size) {
                    Task { proxy.scrollTo(currentID, anchor: .top) }
                }
            }
        }
    }

    @ViewBuilder
    private var rail: some View {
        VStack(spacing: 12) {
            if let short = currentShort {
                ShortsRail(
                    short: short,
                    info: details[short.id],
                    showComments: { panel = panel == .comments ? nil : .comments },
                    showDescription: { panel = .description },
                    wantMore: { Task { await wantMore(like: short) } },
                    notInterested: { notInterested(short) },
                    block: { block(short) }
                )
                Spacer().frame(height: 8)
            }
            ShortsRailButton("Previous Short", systemImage: "chevron.up", shortcut: "↑") { move(by: -1) }
            ShortsRailButton("Next Short", systemImage: "chevron.down", shortcut: "↓") { move(by: 1) }
        }
        .padding(.trailing, 20)
        // One unit as the panel moves it: a button redrawn by the click that opens the panel
        // otherwise took its new place at once, ahead of the column it's in.
        .geometryGroup()
    }

    /// The fullest copy of a Short so far: the feed gives only its id and picture.
    private func video(for short: Video) -> Video {
        if let info = details[short.id] { return info.video }
        if short.title.isEmpty, var playing = controller.info?.video, playing.id == short.id {
            playing.isShort = true
            return playing
        }
        return short
    }

    private var currentShort: Video? {
        shorts.first { $0.id == currentID }.map(video(for:))
    }

    private func readOnThroughSubscriptions() {
        guard selection.fromSubscriptions, source == nil else { return }
        let model = library.subscriptions
        source = ShortsSource(continuation: "start") { cursor in
            let page = try await model.olderShorts(restart: cursor == "start")
            return (page.shorts, page.exhausted ? nil : "more")
        }
        // Already near the end when the shelf is short.
        if shorts.count - selection.index <= 6 { Task { await loadMore() } }
    }

    private func playCurrent() async {
        guard let id = currentID, let index = shorts.firstIndex(where: { $0.id == id }) else { return }
        let short = shorts[index]
        // Scrolled, or asked to play, in a tab that had lost the player.
        if isAway { takeOver() }
        isBoosting = false
        // This one and the next, so the next one's title is there when it arrives.
        for each in [short, shorts[safe: index + 1]].compactMap({ $0 }) where details[each.id] == nil {
            Task { await read(each.id) }
        }
        // Android reads on once six or fewer are left.
        if shorts.count - index <= 6 { Task { await loadMore() } }
        await controller.playShort(video(for: short))
        // Only once this one is up, so the next ones never hold it back.
        guard currentID == id else { return }
        for offset in 1...2 {
            if let next = shorts[safe: index + offset] { controller.prepare(next.id) }
        }
    }

    private func read(_ id: String) async {
        guard let info = await SharedEngine.shortInfo(id: id) else { return }
        details[id] = info
        // The feed doesn't say whose a Short is until now.
        guard source != nil || hasJoinedFeed else { return }
        let blocked = await SharedShorts.isBlocked(info.video)
        if blocked || library.data.isBlocked(info.video.channelId) { remove { $0.id == id } }
    }

    /// Android counts a Short as shown after a second on screen.
    private func recordShown() async {
        guard let id = currentID else { return }
        do { try await Task.sleep(for: .seconds(1)) } catch { return }
        await SharedShorts.recordShown(id)
    }

    private func wantMore(like short: Video) async {
        guard let index = shorts.firstIndex(where: { $0.id == short.id }) else { return }
        do {
            let merged = try await SharedShorts.wantMore(like: short, in: shorts, at: index)
            // A shelf keeps its own order, as on Android; only the liking counts there.
            guard source != nil else { return }
            // The list may have moved on while YouTube answered.
            let known = Set(shorts.map(\.id))
            let fresh = library.shortsForFeed(merged).filter { !known.contains($0.id) }
            guard let now = shorts.firstIndex(where: { $0.id == currentID }) else { return }
            for (offset, each) in fresh.enumerated() {
                shorts.insert(each, at: min(now + 1 + offset * 2, shorts.count))
            }
        } catch {
            print("Shorts: more like this failed: \(error)")
        }
    }

    /// Appends the next stretch of the feed: the Shorts tab's own, or the one a shelf continues into.
    private func loadMore() async {
        guard !isLoadingMore else { return }
        // A source that has run out hands over to the feed.
        if source?.continuation == nil { guard continueIntoFeed || selection.seeded, shortsEnabled else { return } }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page: [Video]
            if let source, source.continuation != nil {
                let next = try await source.load(source.continuation)
                page = next.shorts
                self.source?.continuation = next.continuation
            } else if hasJoinedFeed {
                page = try await SharedShorts.nextPage()
            } else {
                page = try await SharedShorts.open(library.data)
                hasJoinedFeed = true
            }
            let known = Set(shorts.map(\.id))
            shorts += library.shortsForFeed(page).filter { !known.contains($0.id) }
        } catch {
            print("Shorts: next stretch failed: \(error)")
        }
    }

    /// The Shorts are what's on screen: the keys and the player are theirs.
    private func takeOver() {
        controller.claim(for: appState.tabID)
        hasClaimed = true
        // The media keys and headphones move between Shorts here.
        controller.stepShort = { move(by: $0) }
        isFocused = true
        controller.setPage(pageID, visible: true)
        controller.loopsCurrentVideo = true
    }

    private func handOver() {
        isFocused = false
        controller.setPage(pageID, visible: false)
        // Another tab's Shorts keep theirs.
        guard controller.pageOwner == appState.tabID else { return }
        controller.setSpeedBoost(false)
        controller.loopsCurrentVideo = false
        controller.stepShort = nil
    }

    private func move(by offset: Int) {
        guard !isUnder, let index = shorts.firstIndex(where: { $0.id == currentID }),
              let next = shorts[safe: index + offset] else { return }
        withAnimation(.easeInOut(duration: 0.3)) { currentID = next.id }
        isFocused = true
    }

    /// The timed playback mode: counts only time spent playing, and waits while a panel is open.
    private func advanceOnTimer() async {
        guard mode == ShortsPlaybackMode.interval.rawValue else { return }
        var played = 0.0
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(250))
            if controller.isPlaying, !isAway { played += 0.25 }
            if played >= Double(autoScrollSeconds), !isAway, panel == nil, !controller.isPictureInPictureActive, !Task.isCancelled {
                move(by: 1)
                return
            }
        }
    }

    private func boost(_ on: Bool) {
        isBoosting = on && controller.isPlaying
        controller.setSpeedBoost(on)
    }

    /// A double click likes and never takes a like back.
    private func likeOnly(_ short: Video) {
        guard !short.title.isEmpty, !library.data.isLiked(short.id) else { return }
        library.toggleLike(short, learns: false)
    }

    private func notInterested(_ short: Video) {
        library.notInterested(short)
        remove { $0.id == short.id }
    }

    private func block(_ short: Video) {
        guard let channelId = short.channelId else { return }
        library.blockChannel(Channel(id: channelId, name: short.channelName))
        SharedShorts.evictChannel(channelId)
        remove { video(for: $0).channelId == channelId }
    }

    /// Takes Shorts out of the list, moving on if the one showing is among them.
    private func remove(where matches: (Video) -> Bool) {
        let gone = Set(shorts.filter(matches).map(\.id))
        guard !gone.isEmpty else { return }
        if let current = currentID, gone.contains(current),
           let index = shorts.firstIndex(where: { $0.id == current }) {
            let after = shorts[index...].first { !gone.contains($0.id) }
            currentID = (after ?? shorts[..<index].last { !gone.contains($0.id) })?.id
        }
        shorts.removeAll { gone.contains($0.id) }
        if shorts.isEmpty { controller.stop() }
    }
}

/// Times how the Shorts follow a change of width, such as the comments opening:
/// `log show --predicate 'category == "resize"' --last 5m`
@MainActor
private final class SlideMeter {
    private var askedAt: ContinuousClock.Instant?
    private var started = ContinuousClock.now
    private var stepped = ContinuousClock.now
    private var steps = 0
    private var settling: Task<Void, Never>?

    func asked() { askedAt = .now }

    func step() {
        if steps == 0 { started = .now }
        stepped = .now
        steps += 1
        settling?.cancel()
        settling = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            // -1 when no panel was opened or closed, as for a window or sidebar change.
            let wait = askedAt.map { $0.duration(to: started) / .milliseconds(1) } ?? -1
            let took = started.duration(to: stepped) / .milliseconds(1)
            Logger(subsystem: "io.github.aedev.flow.mac", category: "resize")
                .notice("Shorts width changed in \(self.steps) steps over \(took) ms, first after \(wait) ms")
            steps = 0
            askedAt = nil
        }
    }
}

/// While comments are open a click on the video doesn't pause it, and the code doesn't show why.
/// This logs which AppKit view each click lands on. To be taken out once that's known.
private struct ClickTrace: NSViewRepresentable {
    let panel: String?

    func makeNSView(context: Context) -> Tracer { Tracer() }
    func updateNSView(_ view: Tracer, context: Context) { view.panel = panel }
    static func dismantleNSView(_ view: Tracer, coordinator: ()) { view.stop() }

    final class Tracer: NSView {
        var panel: String?
        private var monitor: Any?
        private let log = Logger(subsystem: "io.github.aedev.flow.mac", category: "shorts")

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                // The event can't be handed across actors; it's only read here.
                nonisolated(unsafe) let seen = event
                MainActor.assumeIsolated { self?.note(seen) }
                return event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func note(_ event: NSEvent) {
            guard let window, event.window === window, let root = window.contentView?.superview else { return }
            var chain: [String] = []
            var view = root.hitTest(event.locationInWindow)
            while let each = view, chain.count < 5 {
                chain.append(each.className)
                view = each.superview
            }
            let here = convert(event.locationInWindow, from: nil)
            log.notice("""
                mouse down at \(Double(here.x)),\(Double(here.y)) of \(Double(self.bounds.width))x\(Double(self.bounds.height)), \
                panel \(self.panel ?? "none", privacy: .public): \(chain.joined(separator: " < "), privacy: .public)
                """)
            // The position can come out as NaN, so something above has a broken frame or transform.
            var above: NSView? = self
            while let each = above {
                let frame = NSStringFromRect(each.frame), bounds = NSStringFromRect(each.bounds)
                let transform = each.layer.map { "\($0.transform.m11),\($0.transform.m22)" } ?? "none"
                log.notice("""
                    above: \(each.className, privacy: .public) frame \(frame, privacy: .public) \
                    bounds \(bounds, privacy: .public) scale \(transform, privacy: .public)
                    """)
                above = each.superview
            }
        }
    }
}

/// Eight seconds of a Short and Android lets it seed the reels that follow.
private struct DwellWatch: View {
    let currentID: String?
    @Environment(PlayerController.self) private var controller

    var body: some View {
        let dwelled = controller.requestedID == currentID && controller.currentTime >= 8
        Color.clear.onChange(of: dwelled) {
            if dwelled, let currentID { SharedShorts.noteDwell(currentID) }
        }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// The Shorts section: Android's Shorts tab feed in the vertical player, ranked by FlowNeuro
/// from your subscriptions and what you watch. More Shorts load as you near the end.
struct ShortsFeedView: View {
    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(PlayerController.self) private var controller
    @State private var first: [Video]?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let first {
                ShortsPlayerView(
                    selection: ShortsSelection(shorts: first, index: 0),
                    // The feed has no end, and keeps its own place.
                    source: ShortsSource(continuation: "more") { _ in
                        (try await SharedShorts.nextPage(), "more")
                    }
                )
            } else if let errorMessage {
                ContentUnavailableView {
                    Label("Couldn't Load Shorts", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Try Again") { Task { await load() } }
                        .emptyStateButton()
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // Android pauses the video the moment you're in Shorts, while the feed is still coming.
        .onAppear { if appState.openedVideo == nil { controller.pause() } }
        .task { if first == nil { await load() } }
        .modifier(ShortsSearch())
    }

    private func load() async {
        errorMessage = nil
        do {
            var shorts = library.shortsForFeed(try await SharedShorts.open(library.data))
            // Everything in the first reels already watched: read on before giving up.
            for _ in 0..<3 where shorts.isEmpty {
                shorts = library.shortsForFeed(try await SharedShorts.nextPage())
            }
            if shorts.isEmpty { errorMessage = "YouTube sent no Shorts." } else { first = shorts }
        } catch is CancellationError {
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
