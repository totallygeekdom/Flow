/// The top-level sections shown in the window's sidebar.
///
/// `CaseIterable` lets the UI loop over every section, and `Identifiable`
/// lets SwiftUI's `List` track which row is selected.
public enum SidebarItem: String, CaseIterable, Identifiable, Sendable {
    case home
    case explore
    case shorts
    case subscriptions
    case search
    case library

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: "Home"
        case .explore: "Explore"
        case .shorts: "Shorts"
        case .subscriptions: "Subscriptions"
        case .search: "Search"
        case .library: "Library"
        }
    }

    /// An SF Symbols name. Browse them all in Apple's free "SF Symbols" app.
    public var systemImage: String {
        switch self {
        case .home: "house"
        case .explore: "safari"
        case .shorts: "play.rectangle.on.rectangle"
        case .subscriptions: "play.square.stack"
        case .search: "magnifyingglass"
        case .library: "books.vertical"
        }
    }

    /// The ⌘-number shortcut that jumps to this section (⌘1, ⌘2, ...).
    public var shortcutNumber: Int {
        (Self.allCases.firstIndex(of: self) ?? 0) + 1
    }
}
