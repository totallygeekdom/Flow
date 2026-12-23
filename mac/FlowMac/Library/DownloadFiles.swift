import FlowCore
import Foundation

/// Where downloads are saved: ~/Downloads/Flow unless you choose another folder in Settings.
///
/// The app is sandboxed, so a folder you pick is remembered as a "security-scoped bookmark".
/// Every folder ever picked stays open, so older downloads can still be played and deleted.
@MainActor
enum DownloadFolder {
    static let pathKey = "downloadFolderPath"
    private static let bookmarksKey = "downloadFolderBookmarks"
    private static var opened: [String: URL] = [:]

    /// Reopens the folders picked in earlier runs. Call once at launch.
    static func openRemembered() {
        for data in UserDefaults.standard.array(forKey: bookmarksKey) as? [Data] ?? [] {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, bookmarkDataIsStale: &stale),
                  url.startAccessingSecurityScopedResource() else { continue }
            opened[url.path] = url
        }
    }

    static func choose(_ url: URL) {
        if let data = try? url.bookmarkData(options: .withSecurityScope) {
            var all = UserDefaults.standard.array(forKey: bookmarksKey) as? [Data] ?? []
            all.append(data)
            UserDefaults.standard.set(all, forKey: bookmarksKey)
            opened[url.path] = url
        }
        UserDefaults.standard.set(url.path, forKey: pathKey)
    }

    static func useDefault() { UserDefaults.standard.removeObject(forKey: pathKey) }

    static var downloads: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    }

    static var standard: URL { downloads.appendingPathComponent("Flow", isDirectory: true) }

    /// The folder to save into. A chosen folder that has gone falls back to the default.
    static var current: URL {
        if let path = UserDefaults.standard.string(forKey: pathKey) {
            if path == downloads.path { return downloads }
            if FileManager.default.isWritableFile(atPath: path) { return URL(fileURLWithPath: path, isDirectory: true) }
        }
        return standard
    }

    static func freeBytes(at url: URL) -> Int {
        // The folder may not exist yet, so ask about the nearest one that does.
        var folder = url
        while !FileManager.default.fileExists(atPath: folder.path), folder.path != "/" { folder.deleteLastPathComponent() }
        let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return Int(values?.volumeAvailableCapacityForImportantUsage ?? 0)
    }
}
