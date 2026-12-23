import Foundation

/// A "master backup" made by Flow on Android (Settings > Backup), read into plain Swift values.
///
/// The zip holds `app_data.json` (library and settings) and `engine_brain.json` (what
/// FlowNeuro learned), plus music and recap files the Mac doesn't use yet.
/// Every field is optional while decoding, so backups from older or newer app versions still open.
public struct AndroidBackup: Sendable {
    public static let appDataName = "app_data.json"
    public static let brainName = "engine_brain.json"

    public enum BackupError: Error, Equatable, LocalizedError {
        case notAFlowBackup
        case severalBackups

        public var errorDescription: String? {
            switch self {
            case .notAFlowBackup:
                "That isn't a Flow backup. Choose the flow_master_backup zip from your phone, or the folder it unpacks to."
            case .severalBackups:
                "There's more than one Flow backup in there. Choose one of them."
            }
        }
    }

    /// The most a chosen zip may weigh, so picking some huge file by mistake is turned down unread.
    static let maxZipSize = 512 * 1024 * 1024

    public var appData: AppData
    /// FlowNeuro's brain, still as the JSON text Android wrote. The shared engine reads it.
    public var brainJSON: String?
    /// `app_data.json` untouched, including fields this app doesn't read.
    public var rawAppData: Data?

    public init(appData: AppData, brainJSON: String? = nil) {
        self.appData = appData
        self.brainJSON = brainJSON
    }

    /// Opens what was chosen: the zip Android exported, or the folder it unpacks to
    /// (Safari unzips downloads by itself). The name and file type don't matter.
    public init(contentsOf url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        if values.isDirectory == true {
            try self.init(folder: url)
        } else {
            guard (values.fileSize ?? 0) <= Self.maxZipSize else { throw BackupError.notAFlowBackup }
            try self.init(zip: Data(contentsOf: url))
        }
    }

    /// Opens the zip Android exported. Its files may be inside one folder, as when zipped again on a Mac.
    public init(zip data: Data) throws {
        let archive: ZipArchive
        do {
            archive = try ZipArchive(data: data)
        } catch ZipArchive.ZipError.notAZip {
            throw BackupError.notAFlowBackup
        }
        var top = ""
        if !archive.contains(Self.appDataName) {
            // macOS adds a __MACOSX folder of its own to the zips it makes.
            let nested = archive.names.filter {
                let path = $0.split(separator: "/")
                return path.count == 2 && path[1] == Self.appDataName && path[0] != "__MACOSX"
            }
            guard let found = nested.first else { throw BackupError.notAFlowBackup }
            guard nested.count == 1 else { throw BackupError.severalBackups }
            top = String(found.dropLast(Self.appDataName.count))
        }
        try self.init { try archive.data(for: top + $0) }
    }

    /// Opens an unpacked backup: `folder` itself, or the one folder inside it that holds one.
    public init(folder: URL) throws {
        func holdsBackup(_ directory: URL) -> Bool {
            FileManager.default.fileExists(atPath: directory.appendingPathComponent(Self.appDataName).path)
        }
        var top = folder
        if !holdsBackup(folder) {
            let inside = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            let nested = inside.filter(holdsBackup)
            guard let found = nested.first else { throw BackupError.notAFlowBackup }
            guard nested.count == 1 else { throw BackupError.severalBackups }
            top = found
        }
        try self.init { name in
            let file = top.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: file.path) else { return nil }
            return try Data(contentsOf: file)
        }
    }

    /// `file` returns the named file of the backup, or nil if it has none.
    private init(file: (String) throws -> Data?) throws {
        guard let json = try file(Self.appDataName) else { throw BackupError.notAFlowBackup }
        rawAppData = json
        appData = try JSONDecoder().decode(AppData.self, from: json)
        brainJSON = try file(Self.brainName).map { String(decoding: $0, as: UTF8.self) }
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
        public var subscriptionGroups: [Ignored]?
        public var notes: [Ignored]?
        public var contentPreferences: ContentPreferences?
        public var settings: Settings?

        public init() {}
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
