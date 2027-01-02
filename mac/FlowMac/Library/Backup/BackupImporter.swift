import Foundation
import FlowCore

/// Runs an import from start to finish, and takes one back.
///
/// `@MainActor` means everything here runs on the main thread, like the screens that show it.
/// Reading the file is the slow part, so that happens on a background thread.
@MainActor
@Observable
final class BackupImporter {
    /// A backup that has been opened and is waiting for you to choose what to import.
    struct Opened: Identifiable {
        let id = UUID()
        var backup: AndroidBackup
        var contents: BackupLibrary
        var settings: [String: BackupSettings.Value]
        /// Whether this Mac has recap numbers of its own, which importing the backup's would replace.
        var hasRecapHere = false
        /// The whole file, when it holds several profiles. The rest of this is the running one's part.
        var profiles: (backup: Data, manifest: MasterBackup.Manifest)?

        /// How many items of `part` the backup has. Zero means it can't be chosen.
        func count(_ part: BackupPart) -> Int {
            switch part {
            case .recommendations: backup.brainJSON == nil ? 0 : 1
            case .recap: backup.recapJSON == nil ? 0 : 1
            case .settings: settings.count
            default: contents.count(part)
            }
        }
    }

    struct Report {
        var added: [BackupPart: Int]
        /// The parts outside the library that were swapped for the backup's.
        var replaced: [BackupPart]
        var skipped: [String]
    }

    enum ImportError: LocalizedError {
        case unreadableRecommendations
        case missingUndoCopy

        var errorDescription: String? {
            switch self {
            case .unreadableRecommendations: "The recommendations in this backup couldn't be read, so nothing was imported."
            case .missingUndoCopy: "The copy made before the import couldn't be read, so nothing was changed."
            }
        }
    }

    var opened: Opened?
    private(set) var report: Report?
    var isWorking = false
    /// How far an import from another app has got, and what it added.
    var progress: String?
    var appSummary: String?
    var errorMessage: String?
    /// The last import, if it can still be undone.
    var undoable: ImportSnapshot?

    let snapshots = ProfileStorage.directory.appendingPathComponent("Before Imports", isDirectory: true)

    init() {
        undoable = ImportSnapshot.latest(in: snapshots)
    }

    func open(_ url: URL) async {
        isWorking = true
        defer { isWorking = false }
        report = nil
        do {
            var profiles: (backup: Data, manifest: MasterBackup.Manifest)?
            let allowed = url.startAccessingSecurityScopedResource()
            defer { if allowed { url.stopAccessingSecurityScopedResource() } }
            var data = try Data(contentsOf: url)
            if let manifest = MasterBackup.manifest(in: data) {
                guard let slice = try ProfilesModel.shared.runningSlice(of: data, manifest) else {
                    errorMessage = "This backup has nothing for this profile. Import it from your main profile."
                    return
                }
                profiles = (data, manifest)
                data = slice
            }
            let file = data
            opened = try await Task.detached {
                let backup = try AndroidBackup(file: file)
                return Opened(
                    backup: backup,
                    contents: BackupLibrary(backup),
                    settings: BackupSettings.values(from: backup.appData.settings)
                )
            }.value
            opened?.profiles = profiles
            opened?.hasRecapHere = await !Recap.months().isEmpty
        } catch let error as DecodingError {
            print("Backup import: \(error)")
            errorMessage = "This backup's data isn't in a form Flow Mac understands."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func run(_ opened: Opened, parts: Set<BackupPart>, mode: BackupMode, library: LibraryModel, player: PlayerController) async {
        isWorking = true
        defer { isWorking = false }
        let parts = parts.filter { opened.count($0) > 0 }
        do {
            // 1. Save how things are now. If that fails we stop, with nothing changed.
            let oldBrain = parts.contains(.recommendations) ? try await SharedRecommendations.exportBrain() : nil
            let oldRecap = parts.contains(.recap) ? try await Recap.backupJSON() : nil
            let oldGroups = parts.contains(.subscriptions) ? try await SubscriptionsModel.groupsJSON() : nil
            let snapshot = try ImportSnapshot.save(
                in: snapshots, parts: parts, library: library.data, brainJSON: oldBrain,
                settings: parts.contains(.settings) ? currentSettings() : nil,
                appData: opened.backup.rawAppData,
                recapJSON: oldRecap, groupsJSON: oldGroups
            )
            // 2. Recommendations, the only part that can turn out unreadable.
            if let brain = opened.backup.brainJSON, parts.contains(.recommendations) {
                guard try await SharedRecommendations.importBrain(brain) else {
                    snapshot.delete()
                    throw ImportError.unreadableRecommendations
                }
            }
            // 3. The library. If it can't be saved, put the recommendations back too.
            let merged = opened.contents.merged(into: library.data, parts: parts, mode: mode)
            do {
                try library.replaceLibrary(with: merged.library)
            } catch {
                if let oldBrain { _ = try? await SharedRecommendations.importBrain(oldBrain) }
                snapshot.delete()
                throw error
            }
            // Anything from here on can be undone, even if a later step fails.
            undoable = snapshot
            // 4. The subscription groups, which come with the subscriptions, and the recap.
            var skipped = opened.contents.skipped
            var replaced = BackupPart.allCases.filter { !$0.isInLibrary && parts.contains($0) }
            if parts.contains(.subscriptions), let groups = opened.backup.groupsJSON {
                try await SubscriptionsModel.restoreGroups(groups, replace: mode == .replace)
            }
            if parts.contains(.recap), let recap = opened.backup.recapJSON {
                if try await !Recap.restoreBackup(recap) {
                    replaced.removeAll { $0 == .recap }
                    skipped.append(BackupPart.recap.title)
                }
            }
            // 5. Settings.
            if parts.contains(.settings) {
                for (key, value) in opened.settings { ProfileStorage.store(for: key).set(value.object, forKey: key) }
                settingsChanged(player)
            }
            library.refreshSharedStats()
            report = Report(added: merged.added, replaced: replaced, skipped: skipped)
            if let profiles = opened.profiles {
                await ProfilesModel.shared.restoreOthers(of: profiles.backup, profiles.manifest)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func undo(library: LibraryModel, player: PlayerController) async {
        guard let snapshot = undoable else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            guard let old = snapshot.library else { throw ImportError.missingUndoCopy }
            if snapshot.info.parts.contains(.recommendations) {
                guard let brain = snapshot.brainJSON, try await SharedRecommendations.importBrain(brain) else {
                    throw ImportError.missingUndoCopy
                }
            }
            if snapshot.info.parts.contains(.subscriptions), let groups = snapshot.groupsJSON {
                try await SubscriptionsModel.restoreGroups(groups, replace: true)
            }
            if snapshot.info.parts.contains(.recap) {
                // No copy means there were no numbers before the import.
                if let recap = snapshot.recapJSON {
                    guard try await Recap.restoreBackup(recap) else { throw ImportError.missingUndoCopy }
                } else {
                    try await Recap.clearBackup()
                }
            }
            if let searches = snapshot.searchHistory { UserDefaults.profile.set(searches, forKey: "searchHistory") }
            var data = library.data
            data.restore(snapshot.info.parts, from: old)
            try library.replaceLibrary(with: data)
            if let settings = snapshot.settings {
                for key in settingKeys() {
                    // A setting missing from the copy had never been changed, so go back to its default.
                    if let value = settings[key] {
                        ProfileStorage.store(for: key).set(value, forKey: key)
                    } else {
                        ProfileStorage.store(for: key).removeObject(forKey: key)
                    }
                }
                settingsChanged(player)
            }
            library.refreshSharedStats()
            snapshot.delete()
            undoable = ImportSnapshot.latest(in: snapshots)
            report = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// The settings an import can change: the fixed ones, and a sort order for each playlist that has one.
    private func settingKeys() -> [String] {
        BackupSettings.macKeys + UserDefaults.profile.dictionaryRepresentation().keys
            .filter { $0.hasPrefix(BackupSettings.playlistSortPrefix) }
    }

    private func currentSettings() -> [String: Any] {
        var values: [String: Any] = [:]
        for key in settingKeys() { values[key] = ProfileStorage.store(for: key).object(forKey: key) }
        return values
    }

    /// `@AppStorage` notices changes by itself. The player keeps its own copy of a few, so tell it.
    private func settingsChanged(_ player: PlayerController) {
        let defaults = UserDefaults.profile
        player.autoplay = defaults.object(forKey: "autoplay") as? Bool ?? true
        player.isLooping = defaults.bool(forKey: "loopVideos")
        player.defaultMaxHeight = PlayerController.preferredMaxHeight
        player.shortsRate = Float(defaults.object(forKey: "shortsPlaybackSpeed") as? Double ?? 1)
        player.shortsMaxHeight = UserDefaults.standard.object(forKey: "shortsMaxHeight") as? Int ?? 720
    }
}
