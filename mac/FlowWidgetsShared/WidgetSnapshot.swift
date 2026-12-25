import Foundation

/// What the app leaves for its widgets to draw. A widget runs on its own and can't read the app's
/// files, so both are allowed into one folder of their own (see their entitlements).
struct WidgetSnapshot: Codable, Equatable {
    struct Item: Codable, Equatable, Identifiable {
        var id: String
        var title: String
        var channel: String
        var thumbnail: URL?
        /// How much was watched, 0 to 1, on videos to continue.
        var progress: Double?
        var minutesLeft: Int?
    }

    struct Playlist: Codable, Equatable, Identifiable {
        var id: String
        var name: String
        var count: Int
        var items: [Item]
    }

    struct Day: Codable, Equatable {
        /// "2026-12-23"
        var date: String
        var watchedMs: Int64
    }

    var continueWatching: [Item] = []
    var downloads: [Item] = []
    var downloading = 0
    /// Watch Later first, then your playlists.
    var playlists: [Playlist] = []
    /// The last seven days, oldest first.
    var week: [Day] = []

    static let watchLaterID = "watch-later"

    /// The real home folder: inside the sandbox, the usual call answers with the app's container.
    static var folder: URL {
        let home = getpwuid(getuid()).flatMap { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/FlowWidgets", isDirectory: true)
    }

    static var file: URL { folder.appendingPathComponent("snapshot.json") }

    /// Nil when the app hasn't written one, or it can't be read.
    static func read() -> WidgetSnapshot? {
        try? JSONDecoder().decode(WidgetSnapshot.self, from: Data(contentsOf: file))
    }

    func write() throws {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: Self.file, options: .atomic)
    }
}
