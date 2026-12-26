import AppKit
import FlowCore
import UniformTypeIdentifiers

/// The files behind Android's "Import" and "Export all" on the Playlists page: one playlist each,
/// or a zip of them.
@MainActor
enum PlaylistFiles {
    /// Far above any real playlist, low enough that a wrong file can't exhaust memory.
    private static let maxBytes = 16 * 1024 * 1024
    private static let maxArchiveBytes = 64 * 1024 * 1024

    static func choose() -> [URL] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .zip]
        panel.allowsMultipleSelection = true
        return panel.runModal() == .OK ? panel.urls : []
    }

    /// The playlist files in `url`: every JSON entry of a zip, or the file itself.
    static func texts(in url: URL) throws -> (files: [String], inArchive: Bool) {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maxArchiveBytes else { throw CocoaError(.fileReadTooLarge) }
        let data = try Data(contentsOf: url)
        guard data.starts(with: [0x50, 0x4B, 0x03, 0x04]) else {
            guard data.count <= maxBytes else { throw CocoaError(.fileReadTooLarge) }
            return ([String(decoding: data, as: UTF8.self)], false)
        }
        let zip = try ZipArchive(data: data)
        var total = 0
        var files: [String] = []
        for name in zip.names.sorted() where name.lowercased().hasSuffix(".json") {
            guard let entry = try zip.data(for: name), entry.count <= maxBytes else { continue }
            total += entry.count
            guard total <= maxArchiveBytes else { throw CocoaError(.fileReadTooLarge) }
            files.append(String(decoding: entry, as: UTF8.self))
        }
        return (files, true)
    }

    /// Asks where to save a zip of `files`; how many it holds, or nil if nothing was written.
    static func saveAll(_ files: [(name: String, text: String)], named: String = "flow_playlists.zip") -> Int? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = named
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let target = panel.url else { return nil }
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("flow_playlists")
        defer { try? manager.removeItem(at: folder.deletingLastPathComponent()) }
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            var taken: Set<String> = []
            for file in files {
                // Playlists that share a name get distinct file names, whatever their case.
                let base = SharedEngine.playlistFileName(file.name)
                let stem = String(base.dropLast(".json".count))
                var candidate = base
                var copy = 2
                while !taken.insert(candidate.lowercased()).inserted {
                    candidate = "\(stem) (\(copy)).json"
                    copy += 1
                }
                try file.text.write(to: folder.appendingPathComponent(candidate), atomically: true, encoding: .utf8)
            }
            // macOS zips a folder when it is read "for uploading".
            var coordinationError: NSError?
            var copyError: Error?
            NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading,
                                           error: &coordinationError) { zipped in
                do {
                    try? manager.removeItem(at: target)
                    try manager.copyItem(at: zipped, to: target)
                } catch {
                    copyError = error
                }
            }
            if let error = coordinationError ?? copyError { throw error }
            return files.count
        } catch {
            NSAlert(error: error).runModal()
            return nil
        }
    }
}
