import AppKit
import SwiftUI
import FlowCore
import os

/// State shared across the whole app.
///
/// `@Observable` (macOS 14+) makes SwiftUI redraw any view that reads a
/// property here whenever that property changes. No manual notifications.
@Observable
final class AppState {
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
    /// Whether going full screen for the video also took the window there, to be undone after.
    @ObservationIgnored private var tookWindowFullscreen = false
    /// The window the video page is in: a pop-up or the listening window may have the keyboard.
    @ObservationIgnored weak var videoWindow: NSWindow?
    /// Watches for a window that was asked to go full screen and hasn't begun to.
    @ObservationIgnored private var enteringFullScreen: NSObjectProtocol?
    @ObservationIgnored private var fullScreenAttempt = 0
    /// Where the latest change to full screen came from, for the log.
    @ObservationIgnored private var fullScreenAskedBy = ""

    /// Every way in and out of the video's full screen comes through here.
    func setVideoFullscreen(_ on: Bool, file: String = #fileID, line: Int = #line) {
        MainActor.assumeIsolated { changeVideoFullscreen(on, askedBy: "\(file):\(line)") }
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
        stopWaitingForFullScreen()
        fullScreenAttempt += 1
        fullScreenAskedBy = "window leaving full screen"
        tookWindowFullscreen = false
        isVideoFullscreen = false
    }

    var canGoBack: Bool { !path.isEmpty }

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
    // as Android's player does. `CollapsingVideo` draws it.

    /// Where the video sat when it started to shrink, in the pages' own space; nil otherwise.
    private(set) var collapseFrom: CGRect?
    /// Whether the mini player is at its wide size (double-click).
    var isMiniPlayerWide = false
    /// Which pushed pages are video pages, by how deep each is.
    @ObservationIgnored var videoPages: [Int: Bool] = [:]
    /// Where the video is now, if this page's video can shrink. Set by `CollapseAnchor`.
    @ObservationIgnored var videoToCollapse: (() -> CGRect?)?

    /// True between the page closing and the mini player taking the picture over.
    private var hasLanded = false
    /// How far to drag for the video to reach the mini player.
    private var collapseTravel: CGFloat { pageWidth * 0.5 }
    /// 0 with the video in the page, 1 with it in the mini player's place.
    var collapseProgress: CGFloat {
        collapseFrom == nil ? 0 : hasLanded ? 1 : min(max(swipeOffset / collapseTravel, 0), 1)
    }

    private func beginCollapse() {
        // Read with: log show --last 30m --predicate 'category == "backswipe"'
        let log = Logger(subsystem: "io.github.aedev.flow.mac", category: "backswipe")
        guard collapseFrom == nil, !isTheaterMode, !isVideoFullscreen, videoPages[path.count] == true else {
            log.notice("no shrink: depth \(self.path.count), video page \(self.videoPages[self.path.count] == true), theater \(self.isTheaterMode), full screen \(self.isVideoFullscreen), still shrinking \(self.collapseFrom != nil)")
            return
        }
        collapseFrom = videoToCollapse?()
        if videoToCollapse == nil { log.notice("no shrink: the page's video space was never set up") }
    }

    /// How many pages Back leaves. As on Android, leaving a video goes to where you were before
    /// watching, not to the videos watched on the way, so they all close together.
    private var pagesToLeave: Int {
        guard videoPages[path.count] == true else { return 1 }
        var count = 1
        while count < path.count, videoPages[path.count - count] == true { count += 1 }
        return count
    }

    /// The fingers moved during a back swipe.
    func dragPage(to offset: CGFloat) {
        guard !isFinishingBack else { return }
        if offset > 0, !isSliding {
            beginCollapse()
            isSliding = true
        }
        swipeOffset = offset
    }

    /// Slides the page off to the right (or shrinks its video into the mini player), then goes
    /// back. Used when a swipe is let go past the halfway-ish point, and by the Back button, the
    /// mouse back button and the menu. Theater mode has nothing to slide, so it just leaves.
    func completeBack() {
        guard !isFinishingBack else { return }
        guard canGoBack, !isTheaterMode, !isVideoFullscreen else {
            goBack()
            settle()
            return
        }
        isFinishingBack = true
        // Without a swipe first, the shrinking video has to be on screen before it can move.
        let starting = !isSliding
        if starting { beginCollapse() }
        isSliding = true
        if starting && collapseFrom != nil {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(30))
                finishBack()
            }
        } else {
            finishBack()
        }
    }

    private func finishBack() {
        let collapsing = collapseFrom != nil
        // Android's collapse is a slower glide with no bounce.
        let animation: Animation = collapsing ? .spring(duration: 0.45, bounce: 0) : .easeOut(duration: 0.22)
        withAnimation(animation, completionCriteria: .removed) {
            swipeOffset = collapsing ? collapseTravel : pageWidth
        } completion: {
            // The page is already gone, so pop without a second animation.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                self.goBack()
                self.hasLanded = collapsing
                self.swipeOffset = 0
                self.isSliding = false
            }
            guard collapsing else {
                self.isFinishingBack = false
                return
            }
            // The shrunk video stays, where it landed, while the mini player draws its picture.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                self.collapseFrom = nil
                self.hasLanded = false
                self.isFinishingBack = false
            }
        }
    }

    /// A swipe let go too early: the page springs back.
    func cancelBack() {
        guard !isFinishingBack else { return }
        withAnimation(.spring(duration: 0.3, bounce: collapseFrom == nil ? 0.15 : 0), completionCriteria: .removed) {
            swipeOffset = 0
        } completion: {
            // Unless another swipe has started meanwhile.
            if self.swipeOffset == 0, !self.isFinishingBack { self.settle() }
        }
    }

    private func settle() {
        swipeOffset = 0
        isSliding = false
        collapseFrom = nil
    }

    /// The section you're in was chosen again: back to its first page, or tell Home.
    func reselect(_ item: SidebarItem) {
        if !path.isEmpty {
            path = NavigationPath()
        } else if item == .home {
            homeReselects += 1
        }
    }

    /// The sidebar's search field is in use: show Search, from its first page.
    func openSearch() {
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
        openSearch()
        searchFocusRequest += 1
    }

    /// Leaves the current page: theater mode first, then the page itself.
    func goBack() {
        if isVideoFullscreen {
            setVideoFullscreen(false)
        } else if isTheaterMode {
            isTheaterMode = false
        } else if !path.isEmpty {
            path.removeLast(pagesToLeave)
        }
    }
}
