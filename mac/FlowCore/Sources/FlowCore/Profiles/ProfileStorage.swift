import Foundation

/// Where the profile this launch runs as keeps its files and settings.
///
/// As on Android (`ProfileFiles`), the default profile keeps the exact files and settings the app
/// had before there were profiles, so nothing is ever moved. Every other profile gets its own
/// folder under `Flow/Profiles/<id>/` and its own settings file. Switching relaunches the app, so
/// what is chosen here never changes while it runs.
public enum ProfileStorage {
    public struct Running: Equatable, Sendable {
        /// Blank when there is no list of profiles yet.
        public var id: String
        public var isDefault: Bool

        public init(id: String, isDefault: Bool) {
            self.id = id
            self.isDefault = isDefault
        }
    }

    /// Set once by `attach`, before any store opens.
    nonisolated(unsafe) public private(set) static var running = Running(id: "", isDefault: true)
    /// The running profile's settings. The default profile's are `UserDefaults.standard`.
    nonisolated(unsafe) public private(set) static var defaults = UserDefaults.standard

    public static func attach(_ profile: Running) {
        running = profile.isDefault || isSafe(profile.id) ? profile : Running(id: "", isDefault: true)
        defaults = running.isDefault ? .standard : settings(of: running.id)
    }

    /// What every profile shares (downloads, sync, the list of profiles), and where the default
    /// profile keeps its library.
    public static var base: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow", isDirectory: true)
    }

    /// The running profile's library, engine and notes.
    public static var directory: URL { folder(of: running, in: base) }

    public static func folder(of profile: Running, in base: URL) -> URL {
        profile.isDefault ? base : ownFolder(profile.id, in: base)
    }

    /// A profile other than the default. Ids become folder names, so an unsafe one is a bug.
    public static func ownFolder(_ id: String, in base: URL) -> URL {
        precondition(isSafe(id), "Unsafe profile id")
        return base.appendingPathComponent("Profiles/\(id)", isDirectory: true)
    }

    public static func photo(of id: String, in base: URL = base) -> URL {
        precondition(isSafe(id), "Unsafe profile id")
        return base.appendingPathComponent("profile_avatars/\(id).jpg")
    }

    public static func suiteName(of id: String) -> String {
        precondition(isSafe(id), "Unsafe profile id")
        return "io.github.aedev.flow.mac.profile.\(id)"
    }

    public static func settings(of id: String) -> UserDefaults {
        UserDefaults(suiteName: suiteName(of: id)) ?? .standard
    }

    /// Android's rule for ids (`isSafeProfileId`).
    public static func isSafe(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 64
            && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    /// Removes what a deleted profile kept. The default profile's files are never under these names.
    public static func delete(_ id: String, in base: URL = base) {
        guard isSafe(id), id != running.id else { return }
        try? FileManager.default.removeItem(at: ownFolder(id, in: base))
        try? FileManager.default.removeItem(at: photo(of: id, in: base))
        UserDefaults.standard.removePersistentDomain(forName: suiteName(of: id))
    }

    /// Where `key` is kept: with the device's settings, or the running profile's.
    public static func store(for key: String) -> UserDefaults {
        deviceKeys.contains(key) ? .standard : defaults
    }

    /// Every setting as the running profile sees it, for a backup.
    public static func allSettings() -> [String: Any] {
        var all = defaults.dictionaryRepresentation()
        guard !running.isDefault else { return all }
        let device = UserDefaults.standard.dictionaryRepresentation()
        for key in deviceKeys { all[key] = device[key] }
        return all
    }

    // MARK: Which settings belong to the Mac rather than to a profile

    /// Settings all profiles share: what Android keeps in its device store (downloads, language,
    /// region, player controls), and what only has to do with this Mac. Read and write these
    /// through `UserDefaults.standard`, never `.profile`.
    public static let deviceKeys: Set<String> = [
        "autoBackupFrequency", "autoBackupType", "autoBackupFolder", "autoBackupLastRun",
        "autoDownloadOpenedVideos", "autoDownloadPlaylistAdditions", "channelAutoDownloadEnabled",
        "channelAutoDownloadQuality", "channelAutoDownloadShorts", "channelAutoDownloadWifiOnly",
        "commentGifsWifiOnly", "concurrentDownloads", "contentLanguage", "defaultDownloadCodec",
        "defaultDownloadQuality", "doubleTapSeekSeconds", "doubleTapSeekZone", "downloadAskEveryTime",
        "downloadDialogStyle", "downloadOverWifiOnly", "downloadSubtitleFile", "downloadThreads",
        "downloadsConfirmDelete", "downloadsStorageCard", "downloadsSort", "downloadFolderPath",
        "downloadFolderBookmarks", "frameStepButtons", "fullscreenZoomToFill", "longPressPlaybackSpeed",
        "lowerQualityWhenSmall", "notifDownloadsEnabled", "overlayAudioOnlyEnabled",
        "overlayAutoplayEnabled", "overlayCastEnabled", "overlayCcEnabled", "overlayCommentsEnabled",
        "overlayNextPrevEnabled", "overlayPipEnabled", "overlaySleepTimerEnabled",
        "overlaySpeedIndicatorEnabled", "overlaySponsorBlockEnabled", "pauseVideoWhenMuted",
        "portraitIdleProgressBar", "preferredQuality", "rememberVideoQuality",
        "resumeRewindMinPauseSeconds", "resumeRewindSeconds", "seekIndicatorStyle", "shortsMaxHeight",
        "skipSeconds", "trendingRegion",
        "lastBatchDownloadQuality", "lastDownloadSubtitleLanguage", "lastDownloadType",
        "lastDownloadHeight", "lastDownloadCodec", "lastDownloadAudioLabel",
        "stream_client", "app_lock_enabled", "app_lock_delay_minutes",
        "aiListSourceUrl", "aiListSourceKey", "translation_use_server", "translation_server_type",
        "translation_server_url", "translation_api_key", "translation_target",
        "localSort", "localFoldersView", "localLengthFilter", "localQualityFilter", "localPortraitOnly",
        "localUnwatchedOnly", "localVideosAsGrid", "localHiddenFolders", "localMediaFolders",
        "syncAutomatically", "syncLastPort", "miniPlayerCorner", "settingsPage", "settingsWindowSize",
        "videoPageResize", "appIcon", "artworkCacheSizeMb", "chatWindowOnTop", "listeningWindowOnTop", "listeningWindowShowsQueue", "listeningWindowLarge",
        "listeningWindowWidth", "listeningWindowDrawerHeight", "listeningWindowLastDrawer",
    ]

    /// What a profile is in the middle of, which is never copied into a new one.
    static let stateKeys: Set<String> = [
        "onboardingDone", "onboardingStarted", "lastSubscriptionCheck", "deepFlowActive",
        "deepFlowActivatedAt", "syncMustLeave",
    ]
}

extension UserDefaults {
    /// The running profile's settings.
    public static var profile: UserDefaults { ProfileStorage.defaults }
}
