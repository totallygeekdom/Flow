import AppKit
import FlowCore
import UserNotifications

/// What Settings > Backup can write, with Android's names for the files.
enum BackupKind: String, CaseIterable {
    // The raw values are Android's, as saved for automatic backups.
    case appData = "APP_DATA", engine = "BRAIN", master = "MASTER"

    private var stem: String {
        switch self {
        case .master: "flow_master_backup"
        case .appData: "flow_backup"
        case .engine: "flow_engine"
        }
    }

    private var fileExtension: String { self == .master ? "zip" : "json" }

    /// Automatic backups replace one file; the ones you save yourself are told apart by the time.
    func fileName(at date: Date? = nil) -> String {
        let time = date.map { "_\(Int64($0.timeIntervalSince1970 * 1000))" } ?? ""
        return "\(stem)\(time).\(fileExtension)"
    }
}

/// Gathers everything a backup holds from where the app keeps it.
@MainActor
enum BackupExporter {
    static func data(_ kind: BackupKind, library: LibraryData) async throws -> Data {
        let running = try await profileData(kind, library: library)
        // A master backup holds every profile.
        return kind == .master ? try await ProfilesModel.shared.masterBackup(running: running) : running
    }

    /// The running profile's part alone.
    static func profileData(_ kind: BackupKind, library: LibraryData) async throws -> Data {
        let brain = try await SharedRecommendations.exportBrain()
        if kind == .engine { return Data(brain.utf8) }

        var export = BackupExport(library: library)
        export.settings = ProfileStorage.allSettings()
        export.searchHistory = UserDefaults.profile.string(forKey: "searchHistory")
        // The shared Subscriptions screen keeps groups and bells in its own files.
        let subscriptions = ProfileStorage.directory.appendingPathComponent("Subscriptions", isDirectory: true)
        export.groupsJSON = try? Data(contentsOf: subscriptions.appendingPathComponent("subscription_groups.json"))
        export.channelChecksJSON = try? Data(contentsOf: subscriptions.appendingPathComponent("subscription_checks.json"))
        export.brainJSON = brain
        if kind == .master { export.recapJSON = try await Recap.backupJSON() }
        return try kind == .master ? export.masterBackup() : export.appData()
    }
}

/// Android's automated backups: a copy written into a folder you chose, daily, weekly or monthly.
/// Android wakes itself to do it; the Mac app does it when it is open and one is due.
@MainActor
enum AutoBackup {
    static let frequencyKey = "autoBackupFrequency"
    static let typeKey = "autoBackupType"
    static let folderKey = "autoBackupFolder"
    static let lastRunKey = "autoBackupLastRun"

    /// Days between backups, or nil when they are off.
    private static var periodDays: Double? {
        switch UserDefaults.standard.string(forKey: "autoBackupFrequency") {
        case "DAILY": 1
        case "WEEKLY": 7
        case "MONTHLY": 30
        default: nil
        }
    }

    static func choose(_ folder: URL) throws {
        // The sandbox forgets a folder when the app quits unless it keeps a bookmark to it.
        let bookmark = try folder.bookmarkData(options: .withSecurityScope)
        UserDefaults.standard.set(bookmark, forKey: "autoBackupFolder")
    }

    static func folder(from bookmark: Data) -> URL? {
        var stale = false
        return try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, bookmarkDataIsStale: &stale)
    }

    /// Looks every hour for as long as the app is open.
    static func keepRunning(_ library: LibraryModel) async {
        var saidItFailed = false
        while !Task.isCancelled {
            if let days = periodDays, UserDefaults.standard.data(forKey: "autoBackupFolder") != nil {
                let last = UserDefaults.standard.double(forKey: "autoBackupLastRun")
                if Date.now.timeIntervalSince1970 - last >= days * 86_400 {
                    let worked = (try? await run(library.data)) != nil
                    // It tries again every hour, so a failure is only mentioned once.
                    if worked || !saidItFailed { await notify(worked ? "Backup completed successfully" : "Backup failed") }
                    saidItFailed = !worked
                }
            }
            try? await Task.sleep(for: .seconds(3600))
        }
    }

    /// Writes one backup into the folder, over the last one.
    private(set) static var isRunning = false

    static func run(_ library: LibraryData) async throws {
        isRunning = true
        defer { isRunning = false }
        guard let bookmark = UserDefaults.standard.data(forKey: "autoBackupFolder"), let folder = folder(from: bookmark) else {
            throw CocoaError(.fileNoSuchFile)
        }
        await ProfilesModel.shared.load()
        // With several profiles only a master backup holds them all, as on Android.
        let chosen = UserDefaults.standard.string(forKey: "autoBackupType").flatMap { BackupKind(rawValue: $0) } ?? .appData
        let kind = ProfilesModel.shared.profiles.count > 1 ? .master : chosen
        let data = try await BackupExporter.data(kind, library: library)
        let allowed = folder.startAccessingSecurityScopedResource()
        defer { if allowed { folder.stopAccessingSecurityScopedResource() } }
        try data.write(to: folder.appendingPathComponent(kind.fileName()), options: .atomic)
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: "autoBackupLastRun")
    }

    private static func notify(_ title: String) async {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert])) == true else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        try? await center.add(UNNotificationRequest(identifier: "autoBackup", content: content, trigger: nil))
    }
}
