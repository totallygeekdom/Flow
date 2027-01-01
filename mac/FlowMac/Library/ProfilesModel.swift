import SwiftUI
import FlowCore
import FlowShared

/// One profile, as the screens show it.
struct ProfileItem: Identifiable, Equatable {
    let id: String
    /// As saved. Blank for a default profile that was never renamed.
    let name: String
    let colorKey: String
    let avatarKind: String
    let emoji: String
    let photoVersion: Int64

    var displayName: String { name.isEmpty ? "Default" : name }
}

/// What the editor holds before it is saved.
struct ProfileDraft {
    var name = ""
    var colorKey = "blue"
    var avatarKind = "initial"
    var emoji = ""
    /// A newly picked picture, not stored yet.
    var photo: URL?
    var parts: Set<ProfilePart> = []
}

/// Android's profiles: separate feeds, history and settings for each person. The list is Android's
/// own (`ProfileRegistry`, through the shared core); switching relaunches the app.
@MainActor @Observable
final class ProfilesModel {
    static let shared = ProfilesModel()

    private let core = FlowProfiles(directory: ProfileStorage.base.path)
    private(set) var profiles: [ProfileItem] = []
    private(set) var defaultId = ""
    /// The profile being switched to while the app gets ready to relaunch.
    private(set) var switchingTo: ProfileItem?
    private(set) var isWorking = false
    var message: String?

    /// Says why a switch can't happen now, or nil.
    var refusal: () -> String? = { nil }
    /// Ends what is playing and writes what the leaving profile still holds in memory.
    var beforeSwitch: () async -> Void = {}

    var maxProfiles: Int { Int(core.maxProfiles) }
    var isAtLimit: Bool { profiles.count >= maxProfiles }
    var runningId: String { ProfileStorage.running.id.isEmpty ? defaultId : ProfileStorage.running.id }
    var current: ProfileItem? { profiles.first { $0.id == runningId } }

    /// Chooses the running profile's folder and settings. Call before anything reads either.
    static func attach() {
        let running = FlowProfiles(directory: ProfileStorage.base.path).running()
        ProfileStorage.attach(.init(id: running.id, isDefault: running.isDefault))
    }

    func load() async {
        do {
            let state = try await core.load()
            defaultId = state.defaultId
            profiles = state.profiles.map(Self.item)
            _ = try await core.finishPostSwitch()
        } catch {
            message = error.localizedDescription
        }
    }

    /// Another profile already has this name.
    func isTaken(_ name: String, except id: String?) -> Bool {
        let name = name.trimmingCharacters(in: .whitespaces)
        return profiles.contains { $0.id != id && $0.displayName.caseInsensitiveCompare(name) == .orderedSame }
    }

    func create(_ draft: ProfileDraft, library: LibraryData, andSwitch: Bool) async {
        await work {
            let kind = draft.avatarKind == "photo" ? "initial" : draft.avatarKind
            guard let added = try await core.add(name: draft.name, colorKey: draft.colorKey,
                                                 avatarKind: kind, emoji: draft.emoji) else {
                message = "You already have \(maxProfiles) profiles"
                return
            }
            if !draft.parts.isEmpty {
                do {
                    try await copy(draft.parts, into: added.id, library: library)
                } catch {
                    // A half-copied profile never appears.
                    _ = try await core.remove(id: added.id)
                    ProfileStorage.delete(added.id)
                    message = "Couldn't copy from this profile, so nothing was created"
                    return
                }
            }
            if let photo = draft.photo { try await setPhoto(photo, for: added.id, colorKey: draft.colorKey) }
            await load()
            if andSwitch { await change(to: added.id) }
        }
    }

    func save(_ profile: ProfileItem, _ draft: ProfileDraft) async {
        await work {
            let name = draft.name.trimmingCharacters(in: .whitespaces)
            if name != profile.name { _ = try await core.rename(id: profile.id, name: name) }
            if let photo = draft.photo {
                try await setPhoto(photo, for: profile.id, colorKey: draft.colorKey)
            } else {
                let keepsPhoto = draft.avatarKind == "photo"
                if !keepsPhoto { try? FileManager.default.removeItem(at: ProfileStorage.photo(of: profile.id)) }
                _ = try await core.setAppearance(id: profile.id, colorKey: draft.colorKey,
                                                 avatarKind: draft.avatarKind, emoji: draft.emoji,
                                                 photoVersion: keepsPhoto ? profile.photoVersion : 0)
            }
        }
    }

    func delete(_ id: String) async {
        await work {
            // The registry refuses the default and the running profile.
            if try await core.remove(id: id).boolValue {
                ProfileStorage.delete(id)
                message = "Profile deleted"
            }
        }
    }

    func switchTo(_ id: String) async {
        await work { await change(to: id) }
    }

    private func change(to id: String) async {
        guard id != runningId, let target = profiles.first(where: { $0.id == id }) else { return }
        if let reason = refusal() {
            message = reason
            return
        }
        switchingTo = target
        await beforeSwitch()
        do {
            guard try await core.setActive(id: id).boolValue else { throw CocoaError(.fileNoSuchFile) }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            _ = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
            NSApp.terminate(nil)
        } catch {
            switchingTo = nil
            message = "Couldn't switch profiles. Try again."
        }
    }

    private func copy(_ parts: Set<ProfilePart>, into id: String, library: LibraryData) async throws {
        try await SharedRecommendations.awaitWrites()
        try ProfileSeed.write(id, parts: parts, library: library,
                              from: ProfileStorage.directory, in: ProfileStorage.base)
        let target = ProfileStorage.settings(of: id)
        let source = ProfileStorage.running.isDefault
            ? UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") ?? [:]
            : UserDefaults.standard.persistentDomain(forName: ProfileStorage.suiteName(of: ProfileStorage.running.id)) ?? [:]
        for (key, value) in ProfileSeed.settings(from: source, parts: parts) { target.set(value, forKey: key) }
    }

    /// Keeps a small square copy of the picked picture.
    private func setPhoto(_ source: URL, for id: String, colorKey: String) async throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        guard let jpeg = Self.squareJPEG(source) else {
            message = "Couldn't use that photo"
            return
        }
        let file = ProfileStorage.photo(of: id)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try jpeg.write(to: file, options: .atomic)
        _ = try await core.setAppearance(id: id, colorKey: colorKey, avatarKind: "photo", emoji: "",
                                         photoVersion: Int64(Date().timeIntervalSince1970 * 1000))
    }

    private static func squareJPEG(_ url: URL, side: Int = 512) -> Data? {
        guard let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0,
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                            isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        let crop = min(image.size.width, image.size.height)
        let from = NSRect(x: (image.size.width - crop) / 2, y: (image.size.height - crop) / 2,
                          width: crop, height: crop)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: from, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .jpeg, properties: [.compressionFactor: 0.9])
    }

    private func work(_ body: () async throws -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            try await body()
        } catch {
            message = error.localizedDescription
        }
        if switchingTo == nil { await load() }
    }

    private static func item(_ profile: SharedProfile) -> ProfileItem {
        ProfileItem(id: profile.id, name: profile.name, colorKey: profile.colorKey, avatarKind: profile.avatarKind,
                    emoji: profile.emoji, photoVersion: profile.photoVersion)
    }
}
