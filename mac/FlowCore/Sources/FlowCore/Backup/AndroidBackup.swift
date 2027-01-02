import Foundation

/// A "master backup" made by Flow on Android (Settings > Backup), read into plain Swift values.
///
/// The zip holds `app_data.json` (library and settings) and `engine_brain.json` (what
/// FlowNeuro learned), plus `recap_stats.json` (the recap's numbers) and music files the Mac doesn't use yet.
/// Every field is optional while decoding, so backups from older or newer app versions still open.
public struct AndroidBackup: Sendable {
    public static let appDataName = "app_data.json"
    public static let brainName = "engine_brain.json"
    public static let recapName = "recap_stats.json"

    public enum BackupError: Error, Equatable, LocalizedError {
        case notAFlowBackup

        public var errorDescription: String? {
            "This isn't a Flow backup: it has no app_data.json inside."
        }
    }

    public var appData: AppData
    /// FlowNeuro's brain, still as the JSON text Android wrote. The shared engine reads it.
    public var brainJSON: String?
    /// The recap's numbers, from a master backup, as the JSON text Android wrote.
    public var recapJSON: String?
    /// The subscription groups, as the JSON list the shared Subscriptions code reads. Nil when there are none.
    public var groupsJSON: String? {
        guard let groups = appData.subscriptionGroups, !groups.isEmpty,
              let data = try? JSONEncoder().encode(groups) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
    /// `app_data.json` untouched, including fields this app doesn't read.
    public var rawAppData: Data?

    public init(appData: AppData, brainJSON: String? = nil) {
        self.appData = appData
        self.brainJSON = brainJSON
    }

    /// Opens the zip Android exported.
    public init(zip data: Data) throws {
        let archive = try ZipArchive(data: data)
        guard let json = try archive.data(for: Self.appDataName) else { throw BackupError.notAFlowBackup }
        rawAppData = json
        appData = try JSONDecoder().decode(AppData.self, from: json)
        brainJSON = try archive.data(for: Self.brainName).map { String(decoding: $0, as: UTF8.self) }
        recapJSON = try archive.data(for: Self.recapName).map { String(decoding: $0, as: UTF8.self) }
    }

    /// Opens a master backup zip, or the `app_data.json` Android (or this app) writes on its own.
    public init(file data: Data) throws {
        guard data.first == UInt8(ascii: "{") else {
            self = try AndroidBackup(zip: data)
            return
        }
        rawAppData = data
        appData = try JSONDecoder().decode(AppData.self, from: data)
        // Some other JSON file decodes too, into nothing.
        if appData.viewHistory == nil, appData.subscriptions == nil, appData.playlists == nil, appData.settings == nil {
            throw BackupError.notAFlowBackup
        }
    }

    // MARK: The JSON, field for field

    public struct AppData: Codable, Sendable {
        public var viewHistory: [HistoryItem]?
        public var searchHistory: [Ignored]?
        public var subscriptions: [Subscription]?
        public var playlists: [PlaylistItem]?
        public var playlistVideos: [PlaylistVideo]?
        public var videos: [VideoItem]?
        public var likedVideos: [LikedVideo]?
        public var subscriptionGroups: [SubscriptionGroup]?
        public var notes: [NoteItem]?
        public var savedComments: [SavedComment]?
        public var contentPreferences: ContentPreferences?
        public var settings: Settings?

        public init() {}
    }

    public struct SubscriptionGroup: Codable, Sendable {
        public var name: String
        /// Channel ids, separated by commas.
        public var channelIds: String?
        public var sortOrder: Int?
    }

    public struct Subscription: Codable, Sendable {
        public var channelId: String
        public var channelName: String?
        public var channelThumbnail: String?
        public var isMusic: Bool?
        public var subscribedAt: Int64?
    }

    /// Times are in milliseconds.
    public struct HistoryItem: Codable, Sendable {
        public var videoId: String
        public var title: String?
        public var channelId: String?
        public var channelName: String?
        public var thumbnailUrl: String?
        public var position: Int64?
        public var duration: Int64?
        public var timestamp: Int64?
        public var isMusic: Bool?
        public var isShort: Bool?
        /// A file on the phone rather than a YouTube video.
        public var isLocal: Bool?
    }

    public struct LikedVideo: Codable, Sendable {
        public var videoId: String
        public var title: String?
        public var channelName: String?
        public var thumbnail: String?
        public var durationSeconds: Int64?
        public var likedAt: Int64?
        public var isMusic: Bool?
    }

    public struct PlaylistItem: Codable, Sendable {
        public var id: String
        public var name: String?
        public var isUserCreated: Bool?
        public var isMusic: Bool?
        public var createdAt: Int64?
        public var thumbnailUrl: String?
        public var videoCount: Int?
        public var description: String?
        public var customCover: String?
    }

    public struct PlaylistVideo: Codable, Sendable {
        public var playlistId: String
        public var videoId: String
        public var position: Int64?
        public var addedAt: Int64?
    }

    public struct VideoItem: Codable, Sendable {
        public var id: String
        public var title: String?
        public var channelName: String?
        public var channelId: String?
        public var thumbnailUrl: String?
        /// In seconds.
        public var duration: Int64?
        public var viewCount: Int64?
        public var uploadDate: String?
        public var channelThumbnailUrl: String?
        public var isMusic: Bool?
    }

    public struct NoteItem: Codable, Sendable {
        public var targetId: String
        /// "Video" or "Channel".
        public var kind: String?
        public var text: String?
        public var updatedAt: Int64?
        public var title: String?
        public var channelName: String?
        public var channelId: String?
        public var thumbnailUrl: String?
        public var durationSeconds: Int?
        public var channelAvatarUrl: String?
        public var subscriberCountText: String?
        /// Where it was dragged in the custom order.
        public var position: Int?
    }

    public struct ContentPreferences: Codable, Sendable {
        /// Channel ids only; Android keeps no names for them.
        public var blockedChannels: [String]?
    }

    public struct Settings: Codable, Sendable {
        public var strings: [String: String]?
        public var booleans: [String: Bool]?
        public var ints: [String: Int]?
        public var floats: [String: Double]?
        public var stringSets: [String: [String]]?

        public init(strings: [String: String]? = nil, booleans: [String: Bool]? = nil, ints: [String: Int]? = nil, floats: [String: Double]? = nil, stringSets: [String: [String]]? = nil) {
            self.strings = strings
            self.booleans = booleans
            self.ints = ints
            self.floats = floats
            self.stringSets = stringSets
        }
    }

    /// Something we only count, to say it was skipped.
    public struct Ignored: Codable, Sendable {
        public init(from decoder: Decoder) throws {}
        public func encode(to encoder: Encoder) throws {}
        public init() {}
    }
}
