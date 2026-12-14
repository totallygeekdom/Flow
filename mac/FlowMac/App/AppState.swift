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
    /// Theater mode hides the sidebar and video details so the player fills the window.
    var isTheaterMode = false
}
