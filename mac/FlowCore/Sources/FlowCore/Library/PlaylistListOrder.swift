import Foundation

/// How the Library orders your playlists: Android's `PlaylistListOrder`, under its stored values.
/// `custom` is the order you dragged them into, which is the order they're saved in.
public enum PlaylistListOrder: String, CaseIterable, Identifiable, Sendable {
    case newest, oldest, name, custom

    public var id: String { rawValue }

    public func sorted(_ playlists: [UserPlaylist]) -> [UserPlaylist] {
        sorted(playlists, date: \.createdAt, name: \.name)
    }

    public func sorted(_ playlists: [Playlist]) -> [Playlist] {
        // One saved before this was recorded keeps its place after the dated ones.
        sorted(playlists, date: { $0.savedAt ?? .distantPast }, name: \.title)
    }

    private func sorted<Item>(_ items: [Item], date: (Item) -> Date, name: (Item) -> String) -> [Item] {
        switch self {
        case .newest: items.sorted { date($0) > date($1) }
        case .oldest: items.sorted { date($0) < date($1) }
        case .name: items.sorted { name($0).localizedCaseInsensitiveCompare(name($1)) == .orderedAscending }
        case .custom: items
        }
    }
}
