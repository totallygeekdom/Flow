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
    var selectedSection: SidebarItem? = SidebarItem.start(
        preferred: UserDefaults.profile.integer(forKey: "sidebarDefaultTab"),
        visible: SidebarItem.visible(in: .profile))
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
    var path = PagePath()
    /// The video or Short whose comments should open on Saved once it is on screen.
    var savedCommentsRequest: String?
    /// Theater mode hides the sidebar and video details so the player fills the window.
    var isTheaterMode = false
    /// The video alone on the whole screen, Android's full screen. The window's green button is
    /// not this: it makes the app full screen and leaves the page as it is.
    private(set) var isVideoFullscreen = false
    @ObservationIgnored private let playerScreen = PlayerScreen()
    /// The full screen window covers the screen, so the page gives its picture and controls up.
    /// Set only between arriving and leaving, so neither shows an empty box.
    var videoIsInPlayerScreen = false

    @MainActor
    func showPlayerScreen() { playerScreen.bringForward() }

    /// What to do once the full screen window has gone, for things it would be in the way of.
    @ObservationIgnored private var afterFullScreen: (() -> Void)?

    @MainActor
    func leaveFullScreen(then action: @escaping () -> Void) {
        afterFullScreen = action
        setVideoFullscreen(false)
    }
    /// The pointer is on the full screen exit button or title, which keeps them up.
    /// Goes up when the Shorts page should take the keyboard back.
    var shortsKeysRequest = 0
    @ObservationIgnored var pointerOnFullScreenTitle = false
    /// Whether the full screen player's controls are up, for the title beside the window buttons.
    var fullScreenControlsShown = true
    /// This tab's window: a pop-up or the listening window may have the keyboard.
    @ObservationIgnored weak var videoWindow: NSWindow?

    /// Every way in and out of the video's full screen comes through here.
    func setVideoFullscreen(_ on: Bool, file: String = #fileID, line: Int = #line) {
        MainActor.assumeIsolated { changeVideoFullscreen(on, askedBy: "\(file):\(line)") }
    }

    /// The video's full screen is a window of its own (`PlayerScreen`).
    @MainActor
    private func changeVideoFullscreen(_ on: Bool, askedBy: String) {
        guard on != isVideoFullscreen else { return }
        let log = Logger(subsystem: "io.github.aedev.flow.mac", category: "fullscreen")
        log.notice("full screen \(on), asked by \(askedBy, privacy: .public)")
        guard on else {
            isVideoFullscreen = false
            playerScreen.close()
            return
        }
        guard let window = videoWindow ?? PlayerScreen.appWindow() else {
            return log.error("no window to take full screen from")
        }
        NSApp.activate()
        playerScreen.tab = self
        afterFullScreen = nil
        isVideoFullscreen = playerScreen.open(from: window) { [weak self] in
            guard let self else { return }
            isVideoFullscreen = false
            let next = afterFullScreen
            afterFullScreen = nil
            next?()
        }
    }

    var canGoBack: Bool { openedVideo != nil || innerPageOnTop != nil || !path.isEmpty }

    /// A view shown in place of part of a page, with its own Back button: your channel list, an
    /// open note. It isn't on `path`, so it says so here (`backWithin`) to be swiped away too.
    struct InnerPage {
        let id: UUID
        /// How many pages were pushed when it appeared; it's only on top while that holds.
        let depth: Int
        let close: () -> Void
    }
    /// One per page that has one: the pages underneath stay alive, and keep theirs.
    private var innerPages: [InnerPage] = []
    var innerPageOnTop: InnerPage? { innerPages.last { $0.depth == path.count } }

    func showInnerPage(_ id: UUID, close: @escaping () -> Void) {
        hideInnerPage(id)
        innerPages.append(InnerPage(id: id, depth: path.count, close: close))
    }

    func hideInnerPage(_ id: UUID) {
        innerPages.removeAll { $0.id == id }
    }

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
    /// Set by the mini player while it shows: true for a scroll gesture that is the player's,
    /// to move it, and so not the page's.
    @ObservationIgnored var miniPlayerTakesScroll: ((NSEvent) -> Bool)?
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
            path = PagePath()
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
            path = PagePath()
        }
    }

    /// ⌘F, Go > Search and the other ways into search.
    func focusSearch() {
        setVideoFullscreen(false)
        isTheaterMode = false
        searchFocusRequest += 1
    }

    /// "Play on": takes a video you opened while another device is driven from here.
    /// Shared by every tab: Play on sends a video to the linked device, whichever tab asked.
    static var playElsewhere: ((Video) -> Bool)?

    /// Opens a video's page.
    func open(_ video: Video) {
        if Self.playElsewhere?(video) == true { return }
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
        } else if let inner = innerPageOnTop {
            hideInnerPage(inner.id)
            inner.close()
        } else if !path.isEmpty {
            path.removeLast()
        }
    }
}
