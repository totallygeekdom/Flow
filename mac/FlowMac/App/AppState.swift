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
    /// Counts clicks on Home while already on its first page, so Home can scroll up or refresh.
    var homeReselects = 0
    let search = SearchModel()
    /// The pages pushed on top of the current section (videos, channels).
    var path = NavigationPath()
    /// Theater mode hides the sidebar and video details so the player fills the window.
    var isTheaterMode = false

    var canGoBack: Bool { !path.isEmpty }

    /// How far the current page has been dragged to the right by a back swipe (points).
    var swipeOffset: CGFloat = 0
    /// Width of the window, so a finished swipe knows how far to slide the page.
    var pageWidth: CGFloat = 900

    /// Slides the page off to the right, then goes back. Used when a swipe is let go past
    /// the halfway-ish point, and by the mouse back button and the menu. Theater mode
    /// has nothing to slide, so it just leaves.
    func completeBack() {
        guard canGoBack, !isTheaterMode else { goBack(); swipeOffset = 0; return }
        withAnimation(.easeOut(duration: 0.22)) {
            swipeOffset = pageWidth
        } completion: {
            // The page is already gone, so pop without a second animation.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                self.goBack()
                self.swipeOffset = 0
            }
        }
    }

    /// A swipe let go too early: the page springs back.
    func cancelBack() {
        withAnimation(.spring(duration: 0.3, bounce: 0.15)) { swipeOffset = 0 }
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
        if isTheaterMode {
            isTheaterMode = false
        } else if !path.isEmpty {
            path.removeLast()
        }
    }
}
