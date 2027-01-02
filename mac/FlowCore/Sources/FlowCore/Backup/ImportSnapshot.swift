import Foundation

/// What an import is about to change, saved first so the import can be undone.
///
/// Each one is a folder named after the time it was made, holding:
/// - `library.json`: the whole library as it was
/// - `engine_brain.json`: what FlowNeuro knew, if recommendations were imported
/// - `recap_stats.json`: the recap's numbers, if they were imported and there were any
/// - `subscription_groups.json`: the groups, if subscriptions were imported
/// - `search_history.json`: past searches, if another app's were imported
/// - `settings.plist`: the settings as they were, if settings were imported
/// - `app_data.json`: the backup's own data, untouched. It has details the Mac library
///   doesn't store yet (exact times, subscription groups), which device sync can use later.
public struct ImportSnapshot: Sendable {
    public struct Info: Codable, Sendable {
        public var date: Date
        public var parts: [BackupPart]
    }

    /// How many snapshots to keep; older ones are deleted.
    static let limit = 5

    public let folder: URL
    public let info: Info

    /// Saves everything needed to undo importing `parts`. Throws, having left nothing behind, if any of it can't be written.
    /// `settings` holds the current value of each setting the import may change; leave out the ones that aren't set.
    @discardableResult
    public static func save(
        in directory: URL, parts: Set<BackupPart>, library: LibraryData,
        brainJSON: String?, settings: [String: Any]?, appData: Data?,
        recapJSON: String? = nil, groupsJSON: String? = nil, searchHistory: String? = nil, date: Date = .now
    ) throws -> ImportSnapshot {
        // Milliseconds since 1970, so sorting by name sorts by time.
        let folder = directory.appendingPathComponent(String(Int(date.timeIntervalSince1970 * 1000)), isDirectory: true)
        let info = Info(date: date, parts: BackupPart.allCases.filter(parts.contains))
        do {
            try JSONFileStore<LibraryData>(filename: "library.json", directory: folder).save(library)
            if let brainJSON {
                try Data(brainJSON.utf8).write(to: folder.appendingPathComponent("engine_brain.json"), options: .atomic)
            }
            if let recapJSON {
                try Data(recapJSON.utf8).write(to: folder.appendingPathComponent("recap_stats.json"), options: .atomic)
            }
            if let groupsJSON {
                try Data(groupsJSON.utf8).write(to: folder.appendingPathComponent("subscription_groups.json"), options: .atomic)
            }
            if let searchHistory {
                try Data(searchHistory.utf8).write(to: folder.appendingPathComponent("search_history.json"), options: .atomic)
            }
            if let settings {
                try PropertyListSerialization.data(fromPropertyList: settings, format: .xml, options: 0)
                    .write(to: folder.appendingPathComponent("settings.plist"), options: .atomic)
            }
            try appData?.write(to: folder.appendingPathComponent("app_data.json"), options: .atomic)
            // Last, because a folder without it doesn't count as a snapshot.
            try JSONFileStore<Info>(filename: "info.json", directory: folder).save(info)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        for old in all(in: directory).dropFirst(limit) { old.delete() }
        return ImportSnapshot(folder: folder, info: info)
    }

    /// The most recent snapshot, which is the import "Undo" takes back.
    public static func latest(in directory: URL) -> ImportSnapshot? { all(in: directory).first }

    /// Newest first.
    static func all(in directory: URL) -> [ImportSnapshot] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return folders
            .compactMap { folder in
                JSONFileStore<Info>(filename: "info.json", directory: folder).load().map { ImportSnapshot(folder: folder, info: $0) }
            }
            .sorted { $0.folder.lastPathComponent > $1.folder.lastPathComponent }
    }

    /// Whether an import that hasn't been undone replaced what FlowNeuro knew. Only the last
    /// few imports are remembered.
    public static func replacedRecommendations(in directory: URL) -> Bool {
        all(in: directory).contains { $0.info.parts.contains(.recommendations) }
    }

    public var library: LibraryData? { JSONFileStore<LibraryData>(filename: "library.json", directory: folder).load() }

    public var brainJSON: String? { text("engine_brain.json") }
    public var recapJSON: String? { text("recap_stats.json") }
    public var groupsJSON: String? { text("subscription_groups.json") }
    public var searchHistory: String? { text("search_history.json") }

    private func text(_ name: String) -> String? {
        (try? Data(contentsOf: folder.appendingPathComponent(name))).map { String(decoding: $0, as: UTF8.self) }
    }

    public var settings: [String: Any]? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("settings.plist")) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
    }

    public func delete() { try? FileManager.default.removeItem(at: folder) }
}

extension LibraryData {
    /// Puts the chosen parts back to how they were in `old`, leaving the rest as it is now.
    public mutating func restore(_ parts: [BackupPart], from old: LibraryData) {
        for part in parts {
            switch part {
            case .subscriptions:
                subscriptions = old.subscriptions
                shortsHiddenChannels = old.shortsHiddenChannels
            case .history: history = old.history
            case .liked: liked = old.liked
            case .watchLater: watchLater = old.watchLater
            case .playlists:
                userPlaylists = old.userPlaylists
                savedPlaylists = old.savedPlaylists
            case .blockedChannels: blockedChannels = old.blockedChannels
            case .notes:
                videoNotes = old.videoNotes
                channelNotes = old.channelNotes
                noteInfo = old.noteInfo
            case .savedComments: savedComments = old.savedComments
            case .recommendations, .recap, .settings: break
            }
        }
    }
}
