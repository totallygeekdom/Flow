import AppKit
import SwiftUI
import FlowCore

/// State shared across the whole app.
///
/// `@Observable` (macOS 14+) makes SwiftUI redraw any view that reads a
/// property here whenever that property changes. No manual notifications.
@Observable
final class AppState {
    var selectedSection: SidebarItem? = .home
    var searchText = ""
    /// A search asked for from another page (a hashtag), for the Search page to run.
    var pendingSearch: String?
    /// A video link sent to Flow, waiting for "Play now" or another choice.
    var sharedLink: Video?
    /// Counts clicks on Home while already on its first page, so Home can scroll up or refresh.
    var homeReselects = 0
    let search = SearchModel()
    /// The pages pushed on top of the current section (videos, channels).
    var path = NavigationPath() {
        // Before the screen changes, so the page being left is still the one showing.
        willSet {
            if newValue.count > path.count { pageImages[path.count] = capturePage?() }
        }
        // Only the pages still behind you, and not so many that they fill memory.
        didSet {
            pageImages = pageImages.filter { $0.key < path.count && $0.key >= path.count - 8 }
        }
    }
    /// Pictures of the pages behind the current one, by how deep each was.
    @ObservationIgnored private var pageImages: [Int: NSImage] = [:]
    /// Set by `PageCamera`, which knows where the pages are in the window.
    @ObservationIgnored var capturePage: (() -> NSImage?)?
    /// What "back" returns to, as it looked when you left it.
    var pageBelow: NSImage? { pageImages[path.count - 1] }
    /// Theater mode hides the sidebar and video details so the player fills the window.
    var isTheaterMode = false
    /// The video alone on the whole screen, Android's full screen. The window's green button is
    /// not this: it makes the app full screen and leaves the page as it is.
    private(set) var isVideoFullscreen = false
    /// Whether going full screen for the video also took the window there, to be undone after.
    @ObservationIgnored private var tookWindowFullscreen = false

    /// Every way in and out of the video's full screen comes through here.
    func setVideoFullscreen(_ on: Bool) {
        guard on != isVideoFullscreen else { return }
        isVideoFullscreen = on
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        let windowIsFull = window.styleMask.contains(.fullScreen)
        if on {
            tookWindowFullscreen = !windowIsFull
            if !windowIsFull { window.toggleFullScreen(nil) }
        } else {
            if tookWindowFullscreen, windowIsFull { window.toggleFullScreen(nil) }
            tookWindowFullscreen = false
        }
    }

    /// The window left full screen by its own means (green button, menu), so the video does too.
    func windowLeftFullscreen() {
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

    /// The fingers moved during a back swipe.
    func dragPage(to offset: CGFloat) {
        guard !isFinishingBack else { return }
        if offset > 0 { isSliding = true }
        swipeOffset = offset
    }

    /// Slides the page off to the right, then goes back. Used when a swipe is let go past
    /// the halfway-ish point, and by the mouse back button and the menu. Theater mode
    /// has nothing to slide, so it just leaves.
    func completeBack() {
        guard !isFinishingBack else { return }
        guard canGoBack, !isTheaterMode, !isVideoFullscreen else {
            goBack()
            swipeOffset = 0
            isSliding = false
            return
        }
        isFinishingBack = true
        isSliding = true
        withAnimation(.easeOut(duration: 0.22), completionCriteria: .removed) {
            swipeOffset = pageWidth
        } completion: {
            // The page is already gone, so pop without a second animation.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                self.goBack()
                self.swipeOffset = 0
                self.isSliding = false
                self.isFinishingBack = false
            }
        }
    }

    /// A swipe let go too early: the page springs back.
    func cancelBack() {
        guard !isFinishingBack else { return }
        withAnimation(.spring(duration: 0.3, bounce: 0.15), completionCriteria: .removed) {
            swipeOffset = 0
        } completion: {
            // Unless another swipe has started meanwhile.
            if self.swipeOffset == 0 { self.isSliding = false }
        }
    }

    /// The section you're in was chosen again: back to its first page, or tell Home.
    func reselect(_ item: SidebarItem) {
        if !path.isEmpty {
            path = NavigationPath()
        } else if item == .home {
            homeReselects += 1
        }
    }

    /// Leaves the current page: theater mode first, then the page itself.
    func goBack() {
        if isVideoFullscreen {
            setVideoFullscreen(false)
        } else if isTheaterMode {
            isTheaterMode = false
        } else if !path.isEmpty {
            path.removeLast()
        }
    }
}
