import Foundation

/// What a new profile can copy from the running one (Android's `SlicePart`). History, playlists,
/// likes and notes are never copied.
public enum ProfilePart: String, CaseIterable, Sendable {
    /// Theme, playback and app preferences. Device settings are shared already.
    case settings
    /// Channels and channel groups.
    case subscriptions
    /// What the recommendations engine learned, with blocked and preferred topics and channels.
    case recommendations
}

public enum ProfileSeed {
    /// The settings a new profile starts with. It gets `onboardingDone` either way, so one without
    /// the engine runs first-run setup even if the profile it was copied from had finished it.
    public static func settings(from source: [String: Any], parts: Set<ProfilePart>) -> [String: Any] {
        var seed: [String: Any] = [:]
        if parts.contains(.settings) {
            let copied = Set(BackupSettings.macKeys)
                .subtracting(ProfileStorage.deviceKeys)
                .subtracting(ProfileStorage.stateKeys)
            seed = source.filter { copied.contains($0.key) }
        }
        seed["onboardingDone"] = parts.contains(.recommendations)
        return seed
    }

    public static func library(from source: LibraryData, parts: Set<ProfilePart>) -> LibraryData {
        var library = LibraryData()
        if parts.contains(.subscriptions) {
            library.subscriptions = source.subscriptions
            library.subscribedDates = source.subscribedDates
        }
        if parts.contains(.recommendations) { library.blockedChannels = source.blockedChannels }
        return library
    }

    /// The files copied as they are, by their path inside a profile's folder.
    public static func files(for parts: Set<ProfilePart>) -> [String] {
        var files: [String] = []
        if parts.contains(.subscriptions) { files.append("Subscriptions/subscription_groups.json") }
        if parts.contains(.recommendations) {
            files += ["flow_neuro_brain_v10.json", "flow_neuro_categories_v1.json",
                      "flow_blocked_channel_names_v1.json"].map { "SharedNeuro/datastore/\($0)" }
        }
        return files
    }

    /// Writes a new profile's folder. It is built beside its place and then renamed into it, so a
    /// profile never opens with half a copy.
    public static func write(_ id: String, parts: Set<ProfilePart>, library: LibraryData,
                             from source: URL, in base: URL) throws {
        let files = FileManager.default
        let target = ProfileStorage.ownFolder(id, in: base)
        let partial = target.deletingLastPathComponent().appendingPathComponent(".\(id).partial", isDirectory: true)
        try? files.removeItem(at: partial)
        defer { try? files.removeItem(at: partial) }
        try JSONFileStore<LibraryData>(filename: "library.json", directory: partial)
            .save(Self.library(from: library, parts: parts))
        for path in Self.files(for: parts) {
            let from = source.appendingPathComponent(path)
            guard files.fileExists(atPath: from.path) else { continue }
            let to = partial.appendingPathComponent(path)
            try files.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.copyItem(at: from, to: to)
        }
        try files.moveItem(at: partial, to: target)
    }
}
