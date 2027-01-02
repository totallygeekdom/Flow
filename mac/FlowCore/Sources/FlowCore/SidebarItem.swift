import Foundation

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
    case downloads
    case localMedia

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .home: "Home"
        case .explore: "Explore"
        case .shorts: "Shorts"
        case .subscriptions: "Subscriptions"
        case .search: "Search"
        case .library: "Library"
        case .downloads: "Downloads"
        case .localMedia: "Local Media"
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
        case .downloads: "arrow.down.circle"
        case .localMedia: "externaldrive"
        }
    }

    // MARK: Android's tab settings

    /// Android's `FlowTab.id`, which its order and default tab are saved as. Nil for Search, which
    /// is the field above the Mac's sidebar and not a row.
    public var androidID: Int? {
        switch self {
        case .home: 0
        case .shorts: 1
        case .subscriptions: 3
        case .library: 4
        case .search: nil
        case .explore: 6
        case .downloads: 7
        case .localMedia: 8
        }
    }

    /// Android lets every tab but these two be hidden.
    public var canHide: Bool { self != .subscriptions && self != .library }

    /// Whether the row shows until you say otherwise (Android's defaults).
    public var shownByDefault: Bool {
        switch self {
        case .home, .shorts, .subscriptions, .library: true
        case .explore, .search, .downloads, .localMedia: false
        }
    }

    /// The `UserDefaults` key of the row's switch.
    public var shownKey: String { "sidebarShows.\(rawValue)" }

    /// Every row there can be, in your order. `order` is Android's "0,1,3,…"; rows it leaves out
    /// follow in Android's own order.
    public static func ordered(_ order: String) -> [SidebarItem] {
        let saved = order.split(separator: ",").compactMap { Int($0) }
        var ids: [Int] = []
        for id in saved + Array(0...8) where !ids.contains(id) { ids.append(id) }
        return ids.compactMap { id in allCases.first { $0.androidID == id } }
    }

    /// The rows the sidebar shows. `shows` is each row's switch.
    public static func visible(order: String, shows: (SidebarItem) -> Bool) -> [SidebarItem] {
        ordered(order).filter { !$0.canHide || shows($0) }
    }

    /// The page the app opens on: the chosen tab if it shows, else the first one.
    public static func start(preferred: Int, visible: [SidebarItem]) -> SidebarItem {
        visible.first { $0.androidID == preferred } ?? visible.first ?? .subscriptions
    }

    /// The same, read from the app's saved settings.
    public static func visible(in defaults: UserDefaults) -> [SidebarItem] {
        visible(order: defaults.string(forKey: "sidebarOrder") ?? "") { item in
            // Switching Shorts off takes their row away too, as on Android.
            if item == .shorts, defaults.object(forKey: "shortsContentEnabled") as? Bool == false { return false }
            return defaults.object(forKey: item.shownKey) as? Bool ?? item.shownByDefault
        }
    }
}
