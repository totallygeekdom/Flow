import AppKit
import SwiftUI
import FlowCore
import os

/// Where one window or tab is in the app: its section, pages, back history and search.
///
/// `@Observable` (macOS 14+) makes SwiftUI redraw any view that reads a
/// property here whenever that property changes. No manual notifications.
@Observable
final class AppState {
    /// Tells tabs apart, for which of them has the player.
    let tabID = UUID()
    var selectedSection: SidebarItem? = .home
    var searchText = ""
    /// Goes up to put the cursor in the sidebar's search field, showing the sidebar first.
    private(set) var searchFocusRequest = 0
    /// A search asked for from another page (a hashtag), for the Search page to run.
    var pendingSearch: String?
    /// A video link sent to Flow, waiting for "Play now" or another choice.
    var sharedLink: Video?
    /// Counts clicks on Home while already on its first page, so Home can scroll up or refresh.
    var homeReselects = 0
    /// The full equalizer, opened from the player's settings.
    var showsEqualizer = false
    let search = SearchModel()
    /// The pages pushed on top of the current section (videos, channels).
    var path = NavigationPath()
    /// Theater mode hides the sidebar and video details so the player fills the window.
    var isTheaterMode = false
    /// The video alone on the whole screen, Android's full screen. The window's green button is
    /// not this: it makes the app full screen and leaves the page as it is.
    private(set) var isVideoFullscreen = false {
        didSet {
            let (on, by) = (isVideoFullscreen, fullScreenAskedBy)
            MainActor.assumeIsolated { fullScreenChrome.set(on, askedBy: by, window: videoWindow) }
        }
    }
    @ObservationIgnored private let fullScreenChrome = FullScreenChrome()
    @ObservationIgnored private let videoZoom = VideoZoom()
    /// The player's controls are up, so the full screen toolbar's items are too.
    @ObservationIgnored var fullScreenControlsShown = true {
        didSet {
            let shown = fullScreenControlsShown
            guard shown != oldValue else { return }
            MainActor.assumeIsolated { fullScreenChrome.showToolbarItems(shown) }
        }
    }
    /// The pointer is on the full screen exit button or title, which keeps them up.
    @ObservationIgnored var pointerOnFullScreenTitle = false
    /// Whether going full screen for the video also took the window there, to be undone after.
    @ObservationIgnored private var tookWindowFullscreen = false
    /// This tab's window: a pop-up or the listening window may have the keyboard.
    @ObservationIgnored weak var videoWindow: NSWindow?
    /// Watches for a window that was asked to go full screen and hasn't begun to.
    @ObservationIgnored private var enteringFullScreen: NSObjectProtocol?
    @ObservationIgnored private var fullScreenAttempt = 0
    /// Where the latest change to full screen came from, for the log.
    @ObservationIgnored private var fullScreenAskedBy = ""

    /// Every way in and out of the video's full screen comes through here.
    /// `animated` is for the player's own button, key and click: the video then grows into
    /// place. Leaving because the page is going away is not animated.
    func setVideoFullscreen(_ on: Bool, animated: Bool = false, file: String = #fileID, line: Int = #line) {
        MainActor.assumeIsolated {
            let askedBy = "\(file):\(line)"
            guard animated else {
                videoZoom.cancel()
                return changeVideoFullscreen(on, askedBy: askedBy)
            }
            // A second press while the video is on its way waits for it to arrive.
            guard !videoZoom.isRunning, on != isVideoFullscreen else { return }
            let window = videoWindow ?? FullScreenChrome.appWindow()
            let windowIsFull = window?.styleMask.contains(.fullScreen) == true
            let windowMoves: Notification.Name? = on
                ? (windowIsFull ? nil : NSWindow.didEnterFullScreenNotification)
                : (windowIsFull && tookWindowFullscreen ? NSWindow.didExitFullScreenNotification : nil)
            videoZoom.run(entering: on, in: window, windowMoves: windowMoves) { [weak self] in
                self?.changeVideoFullscreen(on, askedBy: askedBy)
            }
        }
    }

    /// The layout changes only once the window is full screen or on its way there: macOS can
    /// ignore the request without a word, as when the window is on a Space that isn't showing.
    @MainActor
    private func changeVideoFullscreen(_ on: Bool, askedBy: String) {
        // A newer request replaces one still waiting.
        stopWaitingForFullScreen()
        fullScreenAttempt += 1
        guard on != isVideoFullscreen else { return }
        fullScreenAskedBy = askedBy
        let window = videoWindow ?? FullScreenChrome.appWindow()
        let windowIsFull = window?.styleMask.contains(.fullScreen) == true
        guard on else {
            isVideoFullscreen = false
            if tookWindowFullscreen, windowIsFull { window?.toggleFullScreen(nil) }
            tookWindowFullscreen = false
            return
        }
        guard let window else { return logFullScreen("no window to take full screen, asked by \(askedBy)") }
        if windowIsFull {
            tookWindowFullscreen = false
            isVideoFullscreen = true
            return
        }
        let attempt = fullScreenAttempt
        enteringFullScreen = NotificationCenter.default.addObserver(
            forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, attempt == self.fullScreenAttempt else { return }
                self.stopWaitingForFullScreen()
                self.tookWindowFullscreen = true
                self.isVideoFullscreen = true
            }
        }
        logFullScreen("asking window #\(window.windowNumber) to go full screen, asked by \(askedBy)")
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.toggleFullScreen(nil)
        Task { @MainActor in
            // The style says full screen from the start of the animation, not its end.
            try? await Task.sleep(for: .seconds(3))
            guard attempt == fullScreenAttempt, !window.styleMask.contains(.fullScreen) else { return }
            logFullScreen("window #\(window.windowNumber) never went full screen")
            stopWaitingForFullScreen()
            fullScreenAskedBy = "the window not going full screen"
            tookWindowFullscreen = false
            isVideoFullscreen = false
        }
    }

    private func stopWaitingForFullScreen() {
        if let enteringFullScreen { NotificationCenter.default.removeObserver(enteringFullScreen) }
        enteringFullScreen = nil
    }

    private func logFullScreen(_ text: String) {
        Logger(subsystem: "io.github.aedev.flow.mac", category: "fullscreen").notice("\(text, privacy: .public)")
    }

    /// The window left full screen by its own means (green button, menu), so the video does too.
    func windowLeftFullscreen() {
        // Our own way out also ends here, with the video still on its way back to the page.
        if isVideoFullscreen { MainActor.assumeIsolated { videoZoom.cancel() } }
        stopWaitingForFullScreen()
        fullScreenAttempt += 1
        fullScreenAskedBy = "window leaving full screen"
        tookWindowFullscreen = false
        isVideoFullscreen = false
    }

    var canGoBack: Bool { openedVideo != nil || !path.isEmpty }

    /// The video whose page is up, laid over the navigation stack (`VideoLayer`).
    private(set) var openedVideo: Video?
    /// The opened video's title, as its page shows it.
    var videoTitle = ""
    /// What the page underneath calls itself while the video is over it; nil once it sets off.
    var coveringTitle: String? { openedVideo != nil && !isLeavingVideo ? videoTitle : nil }
    /// Changes each time a video is opened, so each gets a fresh page.
    private(set) var videoKey = 0

    /// How far the current page has been dragged to the right by a back swipe (points).
    private(set) var swipeOffset: CGFloat = 0
    /// True from the first move of a back swipe until the page has come to rest, so what's
    /// underneath stays there while the page springs back.
    private(set) var isSliding = false
    /// True while a page is sliding away, when another "back" would skip a page.
    private(set) var isFinishingBack = false
    /// Width of the page, so a finished swipe knows how far to slide it.
    var pageWidth: CGFloat = 900

    // Leaving a video page shrinks the video into the mini player instead of sliding the page,
    // and the mini player grows back into its page, as Android's player does. `CollapsingVideo`
    // draws the moving picture.

    /// Where the video sits in its page, in the floating layers' space; nil when nothing moves.
    private(set) var collapseFrom: CGRect?
    /// 0 with the video in the page, 1 with it in the mini player's place.
    private(set) var collapseProgress: CGFloat = 0
    private(set) var copyOpacity: CGFloat = 1
    /// The mini player stands aside while the moving picture is on its way to or from its place.
    private(set) var hidesMiniPlayer = false
    /// The moving picture has its first frame.
    private(set) var isCopyReady = false
    /// The frame that was on screen when the move began, under the moving picture until (if ever)
    /// that has one of its own.
    private(set) var collapseStill: CGImage?
    /// Set by `CollapseAnchor`.
    @ObservationIgnored var frameOnScreen: (() -> CGImage?)?
    @ObservationIgnored var videoHasEnded: (() -> Bool)?
    /// The video's page is on its way out, so its Back button goes.
    private(set) var isLeavingVideo = false
    /// On the way from the mini player to the page.
    private(set) var isExpanding = false
    /// Whether the mini player is at its wide size (double-click).
    var isMiniPlayerWide = false
    /// A two-finger swipe there moves the mini player, not the page.
    @ObservationIgnored var isPointerOnMiniPlayer = false
    /// Where the video is now, if this page's video can move; pass true to ask without logging.
    /// Set by `CollapseAnchor`.
    @ObservationIgnored var videoToCollapse: ((Bool) -> CGRect?)?
    /// Hides or shows the page's own picture while the moving one stands in for it.
    @ObservationIgnored var setPageVideoHidden: ((Bool) -> Void)?
    /// The size of the space the picture moves in.
    @ObservationIgnored var floatingSize = CGSize.zero
    /// How far to drag for the video to reach the mini player.
    private var collapseTravel: CGFloat { pageWidth * 0.5 }
    private var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // Android's two springs: a slower glide with no bounce down, a quicker one up.
    private static let shrinking = Animation.interpolatingSpring(stiffness: 130, damping: 22.8)
    private static let growing = Animation.interpolatingSpring(stiffness: 300, damping: 31)
    /// `VideoLayer` slides a leaving video page down this far.
    static let pageDrop: CGFloat = 27

    private func beginCollapse() {
        // Read with: log show --last 30m --predicate 'category == "backswipe"'
        let log = Logger(subsystem: "io.github.aedev.flow.mac", category: "backswipe")
        guard collapseFrom == nil, !reducesMotion, !isTheaterMode, !isVideoFullscreen,
              openedVideo != nil else {
            log.notice("no shrink: depth \(self.path.count), video page \(self.openedVideo != nil), theater \(self.isTheaterMode), full screen \(self.isVideoFullscreen), reduce motion \(self.reducesMotion), still moving \(self.collapseFrom != nil)")
            return
        }
        guard let frame = videoToCollapse?(false) else {
            if videoToCollapse == nil { log.notice("no shrink: the page's video space was never set up") }
            return
        }
        collapseFrom = frame
        hidesMiniPlayer = true
        takeStill()
        // A drag doesn't wait for the picture itself, so the time limit on it is started here.
        Task { @MainActor in await waitForCopy() }
    }

    /// With the frame in hand the picture can move at once, instead of after its own first one.
    private func takeStill() {
        collapseStill = frameOnScreen?()
        // A finished video's moving picture never gets a frame, so there's nothing to wait for.
        if collapseStill != nil || videoHasEnded?() == true { copyBecameReady() }
    }

    /// The moving picture can be seen now.
    func copyBecameReady() {
        guard collapseFrom != nil else { return }
        isCopyReady = true
        // Two pictures of one video would otherwise be on screen.
        if !isExpanding { setPageVideoHidden?(true) }
    }

    /// Waits for the moving picture's first frame, but not for long. A video that has finished
    /// gives a new picture no frame at all, so it then moves as the black the page shows.
    @MainActor private func waitForCopy() async {
        for _ in 0..<15 where !isCopyReady {
            try? await Task.sleep(for: .milliseconds(16))
        }
        if !isCopyReady { copyBecameReady() }
    }

    @MainActor private func animate(_ animation: Animation, _ changes: () -> Void) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            withAnimation(animation, completionCriteria: .logicallyComplete) {
                changes()
            } completion: {
                continuation.resume()
            }
        }
    }

    private func withoutAnimation(_ changes: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, changes)
    }

    /// The fingers moved during a back swipe.
    func dragPage(to offset: CGFloat) {
        guard !isFinishingBack else { return }
        if offset > 0, !isSliding {
            beginCollapse()
            isSliding = true
        }
        swipeOffset = offset
        if collapseFrom != nil { collapseProgress = min(max(offset / collapseTravel, 0), 1) }
    }

    /// Slides the page off to the right (or shrinks its video into the mini player), then goes
    /// back. Used when a swipe is let go past the halfway-ish point, and by the Back button, the
    /// mouse back button and the menu. Theater mode has nothing to slide, so it just leaves.
    func completeBack() {
        guard !isFinishingBack else { return }
        guard canGoBack, !isTheaterMode, !isVideoFullscreen, !(reducesMotion && !isSliding) else {
            goBack()
            settle()
            return
        }
        isFinishingBack = true
        if !isSliding { beginCollapse() }
        isSliding = true
        if collapseFrom != nil {
            Task { @MainActor in await shrinkIntoMiniPlayer() }
        } else {
            slideAway()
        }
    }

    private func slideAway() {
        withAnimation(.easeOut(duration: 0.22), completionCriteria: .removed) {
            swipeOffset = pageWidth
        } completion: {
            // The page is already gone, so pop without a second animation.
            self.withoutAnimation {
                self.goBack()
                self.settle()
            }
            self.isFinishingBack = false
        }
    }

    /// The page fades from over the one you came from while its video travels, then goes.
    @MainActor private func shrinkIntoMiniPlayer() async {
        await waitForCopy()
        let key = videoKey
        // The title bar is the page's again as soon as the video sets off, not when it lands.
        isLeavingVideo = true
        await animate(Self.shrinking) { collapseProgress = 1 }
        withoutAnimation {
            // Unless another video was opened on the way.
            if videoKey == key { openedVideo = nil }
            swipeOffset = 0
            isSliding = false
        }
        // The mini player fades in over the picture, which stays until it has its own.
        withAnimation(.easeOut(duration: 0.15)) { hidesMiniPlayer = false }
        try? await Task.sleep(for: .milliseconds(250))
        settle()
        isFinishingBack = false
    }

    /// The mini player was clicked: its video grows into its page.
    func openFromMiniPlayer(_ video: Video) {
        guard !reducesMotion, collapseFrom == nil, !isFinishingBack else {
            open(video)
            return
        }
        isFinishingBack = true
        isExpanding = true
        collapseProgress = 1
        collapseFrom = .zero
        takeStill()
        // The picture is already in its place, so the mini player goes in the same moment.
        if collapseStill != nil { hidesMiniPlayer = true }
        Task { @MainActor in await grow(into: video) }
    }

    @MainActor private func grow(into video: Video) async {
        await waitForCopy()
        hidesMiniPlayer = true
        // Not yet to be seen: the page is clear until the video is most of the way there.
        withoutAnimation { open(video) }
        // Wait for its video to stop moving.
        var found: CGRect?
        for _ in 0..<40 {
            try? await Task.sleep(for: .milliseconds(16))
            // One picture on screen: the page's own waits for the moving one to arrive.
            setPageVideoHidden?(true)
            let frame = videoToCollapse?(true)?.offsetBy(dx: 0, dy: -Self.pageDrop * collapseProgress)
            if let frame, frame == found { break }
            found = frame
        }
        if let found {
            collapseFrom = found
            setPageVideoHidden?(true)
            await animate(Self.growing) { collapseProgress = 0 }
        }
        // The page's picture comes back under the moving one, which then fades off it.
        setPageVideoHidden?(false)
        await animate(.easeOut(duration: 0.2)) {
            collapseProgress = 0
            copyOpacity = 0
        }
        settle()
        isFinishingBack = false
    }

    /// A swipe let go too early: the page springs back.
    func cancelBack() {
        guard !isFinishingBack else { return }
        withAnimation(.spring(duration: 0.3, bounce: collapseFrom == nil ? 0.15 : 0), completionCriteria: .removed) {
            swipeOffset = 0
            collapseProgress = 0
        } completion: {
            // Unless another swipe has started meanwhile.
            if self.swipeOffset == 0, !self.isFinishingBack { self.settle() }
        }
    }

    private func settle() {
        setPageVideoHidden?(false)
        swipeOffset = 0
        isSliding = false
        collapseFrom = nil
        collapseStill = nil
        collapseProgress = 0
        copyOpacity = 1
        hidesMiniPlayer = false
        isCopyReady = false
        isExpanding = false
        isLeavingVideo = false
    }

    /// The section you're in was chosen again: back to its first page, or tell Home.
    func reselect(_ item: SidebarItem) {
        if canGoBack {
            dismissVideo()
            path = NavigationPath()
        } else if item == .home {
            homeReselects += 1
        }
    }

    /// A search was run: show Search, from its first page.
    func openSearch() {
        dismissVideo()
        if selectedSection != .search {
            selectedSection = .search
        } else if !path.isEmpty {
            path = NavigationPath()
        }
    }

    /// ⌘F, Go > Search and the other ways into search.
    func focusSearch() {
        setVideoFullscreen(false)
        isTheaterMode = false
        searchFocusRequest += 1
    }

    /// Opens a video's page.
    func open(_ video: Video) {
        videoKey += 1
        videoTitle = video.title
        openedVideo = video
    }

    /// The next video takes over the page that's up (autoplay, the queue).
    func replaceOpenedVideo(_ video: Video) {
        videoTitle = video.title
        openedVideo = video
    }

    /// Somewhere else was asked for: the video steps aside into the mini player, as on Android.
    func dismissVideo() {
        guard openedVideo != nil else { return }
        // Still on its way in or out: no second animation on top of the first.
        guard !isFinishingBack else {
            openedVideo = nil
            return
        }
        setVideoFullscreen(false)
        isTheaterMode = false
        completeBack()
    }

    /// Takes the video's page down at once, with no mini player left behind.
    func closeVideoPage() {
        setVideoFullscreen(false)
        isTheaterMode = false
        openedVideo = nil
    }

    /// Leaves the current page: theater mode first, then the page itself.
    func goBack() {
        if isVideoFullscreen {
            setVideoFullscreen(false)
        } else if isTheaterMode {
            isTheaterMode = false
        } else if openedVideo != nil {
            openedVideo = nil
        } else if !path.isEmpty {
            path.removeLast()
        }
    }
}
