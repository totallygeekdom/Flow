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
    /// The pages pushed on top of the current section (videos, channels).
    var path = NavigationPath()
    /// Theater mode hides the sidebar and video details so the player fills the window.
    var isTheaterMode = false
}
