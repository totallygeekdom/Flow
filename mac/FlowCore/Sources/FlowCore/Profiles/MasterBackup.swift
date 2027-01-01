import Foundation

/// A master backup that holds several profiles, laid out as Android's `MasterBackupZip`: the
/// default profile's files at the root, where an app from before profiles finds them, every other
/// profile's under `profiles/<id>/`, pictures under `profile_avatars/`, and a manifest.
public enum MasterBackup {
    public static let manifestName = "manifest.json"
    /// The running profile's copy for this backup, written when it is left.
    public static let sliceName = "slice.zip"
    /// A restore that waits for its profile to open.
    public static let pendingName = "pending_restore.zip"

    public struct Avatar: Codable, Equatable, Sendable {
        public var kind: String
        public var emoji: String
        public var photoVersion: Int64

        public init(kind: String, emoji: String, photoVersion: Int64) {
            self.kind = kind
            self.emoji = emoji
            self.photoVersion = photoVersion
        }
    }

    public struct Profile: Codable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var colorKey: String
        public var avatar: Avatar

        public init(id: String, name: String, colorKey: String, avatar: Avatar) {
            self.id = id
            self.name = name
            self.colorKey = colorKey
            self.avatar = avatar
        }

        // Android leaves out nothing it writes, but tolerates what is missing; so does this.
        public init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            id = try values.decode(String.self, forKey: .id)
            name = try values.decodeIfPresent(String.self, forKey: .name) ?? ""
            colorKey = try values.decodeIfPresent(String.self, forKey: .colorKey) ?? ""
            avatar = try values.decodeIfPresent(Avatar.self, forKey: .avatar)
                ?? Avatar(kind: "initial", emoji: "", photoVersion: 0)
        }
    }

    public struct Manifest: Codable, Equatable, Sendable {
        public var format = "flow-master"
        public var version = 1
        public var defaultId: String
        public var profiles: [Profile]
        public var included: [String]

        public init(defaultId: String, profiles: [Profile], included: [String]) {
            self.defaultId = defaultId
            self.profiles = profiles
            self.included = included
        }
    }

    /// Puts each profile's own master backup together. `included` is the profiles that had one.
    public static func combine(slices: [String: Data], profiles: [Profile], defaultId: String,
                               avatars: [String: Data]) throws -> Data {
        var files: [(name: String, data: Data)] = []
        for profile in profiles {
            guard let slice = slices[profile.id] else { continue }
            let zip = try ZipArchive(data: slice)
            let prefix = profile.id == defaultId ? "" : "profiles/\(profile.id)/"
            for name in zip.names.sorted() {
                guard !name.contains("/"), name != manifestName, let data = try zip.data(for: name) else { continue }
                files.append((prefix + name, data))
            }
        }
        for (id, picture) in avatars.sorted(by: { $0.key < $1.key }) {
            // Android's name for it. It reads the picture by its contents, not by this ending.
            files.append(("profile_avatars/\(id).webp", picture))
        }
        let manifest = Manifest(defaultId: defaultId, profiles: profiles,
                                included: profiles.map(\.id).filter { slices[$0] != nil })
        files.append((manifestName, try JSONEncoder().encode(manifest)))
        return ZipWriter.archive(files)
    }

    /// Nil for anything but a master backup with profiles.
    public static func manifest(in backup: Data) -> Manifest? {
        guard let zip = try? ZipArchive(data: backup), let data = try? zip.data(for: manifestName),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
              ProfileStorage.isSafe(manifest.defaultId),
              manifest.profiles.allSatisfy({ ProfileStorage.isSafe($0.id) }) else { return nil }
        return manifest
    }

    /// One profile's master backup out of a combined one; nil `profile` is the default's.
    public static func slice(of backup: Data, profile: String?) throws -> Data? {
        let zip = try ZipArchive(data: backup)
        let prefix = profile.map { "profiles/\($0)/" } ?? ""
        var files: [(name: String, data: Data)] = []
        for name in zip.names.sorted() where name.hasPrefix(prefix) {
            let short = String(name.dropFirst(prefix.count))
            guard !short.contains("/"), short != manifestName, let data = try zip.data(for: name) else { continue }
            files.append((short, data))
        }
        return files.isEmpty ? nil : ZipWriter.archive(files)
    }

    public static func avatar(of backup: Data, profile: String) -> Data? {
        guard let zip = try? ZipArchive(data: backup) else { return nil }
        return (try? zip.data(for: "profile_avatars/\(profile).webp")) ?? nil
    }
}
