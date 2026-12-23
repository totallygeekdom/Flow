import AVFoundation
import AppKit
import FlowCore
import Observation

/// A video file on this Mac.
struct LocalFile: Identifiable, Hashable, Sendable {
    /// Made from the path, so history finds the file again. Its video id is "local_<id>".
    let id: Int64
    let url: URL
    let title: String
    let duration: Double
    let sizeBytes: Int64
    let dateAdded: Date
    let width: Int
    let height: Int
    /// The folder the file is in.
    let folderId: String
    let artist: String
    let thumbnailURL: URL?

    var videoId: String { LocalMedia.prefix + String(id) }
    var folderName: String { URL(fileURLWithPath: folderId).lastPathComponent }

    var video: Video {
        Video(id: videoId, title: title, channelName: artist.isEmpty ? folderName : artist,
              duration: duration > 0 ? duration : nil, thumbnailURL: thumbnailURL)
    }
}

/// Android's `LocalMediaIds`: a `local_` id never names a YouTube video, so nothing online and no
/// recommendation signal may use it.
enum LocalMedia {
    static let prefix = "local_"

    static func isLocal(_ id: String) -> Bool { id.hasPrefix(prefix) }
}

/// The videos in the folders you gave Flow. Picking a folder is the Mac's version of Android's
/// media permission: the sandbox shows the app nothing else.
@MainActor
@Observable
final class LocalMediaStore {
    static let shared = LocalMediaStore()

    private(set) var files: [LocalFile] = []
    private(set) var folders: [URL] = []
    private(set) var isScanning = false
    /// Android's hidden folders, by the folder's path.
    private(set) var hiddenFolders: [String] = UserDefaults.standard.stringArray(forKey: "localHiddenFolders") ?? []

    @ObservationIgnored private var scan: Task<Void, Never>?

    /// What AVPlayer plays. Android also lists MKV, WebM and AVI, which macOS can't play.
    private nonisolated static let extensions: Set<String> = ["mp4", "m4v", "mov", "3gp"]
    private static let bookmarksKey = "localMediaFolders"

    private init() {
        let saved = UserDefaults.standard.array(forKey: Self.bookmarksKey) as? [Data] ?? []
        folders = saved.compactMap { data in
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope,
                                     bookmarkDataIsStale: &stale) else { return nil }
            // Kept open while the app runs, since the player reads the files at any time.
            _ = url.startAccessingSecurityScopedResource()
            return url
        }
    }

    /// Asks for folders to show.
    func addFolders() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.directoryURL = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
        panel.message = "Choose folders with videos for Flow to show."
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls where !folders.contains(url) {
            _ = url.startAccessingSecurityScopedResource()
            folders.append(url)
        }
        saveBookmarks()
        refresh()
    }

    func removeFolder(_ url: URL) {
        url.stopAccessingSecurityScopedResource()
        folders.removeAll { $0 == url }
        saveBookmarks()
        refresh()
    }

    private func saveBookmarks() {
        let data = folders.compactMap { try? $0.bookmarkData(options: .withSecurityScope) }
        UserDefaults.standard.set(data, forKey: Self.bookmarksKey)
    }

    func setHidden(_ folderId: String, _ hidden: Bool) {
        hiddenFolders.removeAll { $0 == folderId }
        if hidden { hiddenFolders.append(folderId) }
        UserDefaults.standard.set(hiddenFolders, forKey: "localHiddenFolders")
    }

    /// Reads the folders again.
    func refresh() {
        scan?.cancel()
        let roots = folders
        isScanning = true
        scan = Task {
            let found = await Self.read(roots)
            guard !Task.isCancelled else { return }
            files = found
            isScanning = false
        }
    }

    /// Waits for the first look, for a video opened from History before this page was.
    func file(for videoId: String) async -> LocalFile? {
        if files.isEmpty {
            if !isScanning { refresh() }
            await scan?.value
        }
        return files.first { $0.videoId == videoId }
    }

    /// What the player needs to play a file, in the shape a YouTube video has.
    func playerInfo(for video: Video) async throws -> PlayerInfo {
        guard let file = await file(for: video.id),
              FileManager.default.fileExists(atPath: file.url.path) else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: video.title])
        }
        let format = StreamFormat(itag: 0, url: file.url, mimeType: "video/mp4; codecs=avc1", bitrate: 0,
                                  width: file.width, height: file.height, qualityLabel: nil,
                                  isDefaultAudioTrack: true)
        return PlayerInfo(video: file.video, description: "", isLive: false, hlsManifestURL: nil,
                          muxedFormats: [format], adaptiveFormats: [])
    }

    /// Moves files to the Trash.
    func trash(_ doomed: [LocalFile]) -> Int {
        let gone = doomed.filter { (try? FileManager.default.trashItem(at: $0.url, resultingItemURL: nil)) != nil }
        files.removeAll { gone.contains($0) }
        return gone.count
    }

    // MARK: - Reading

    private nonisolated static func read(_ roots: [URL]) async -> [LocalFile] {
        var found: [LocalFile] = []
        var seen: Set<String> = []
        for url in videoURLs(in: roots) where seen.insert(url.path).inserted {
            if Task.isCancelled { break }
            found.append(await describe(url))
        }
        return found
    }

    private nonisolated static func videoURLs(in roots: [URL]) -> [URL] {
        var urls: [URL] = []
        for root in roots {
            let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil,
                                                      options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while let url = walk?.nextObject() as? URL {
                if extensions.contains(url.pathExtension.lowercased()) { urls.append(url) }
            }
        }
        return urls
    }

    private nonisolated static func describe(_ url: URL) async -> LocalFile {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .addedToDirectoryDateKey, .creationDateKey])
        let asset = AVURLAsset(url: url)
        let duration = (try? await asset.load(.duration))?.seconds ?? 0
        var size = CGSize.zero
        if let track = (try? await asset.loadTracks(withMediaType: .video))?.first,
           let shape = try? await track.load(.naturalSize, .preferredTransform) {
            // A phone's upright clip is stored on its side.
            let turned = shape.0.applying(shape.1)
            size = CGSize(width: abs(turned.width), height: abs(turned.height))
        }
        var artist = ""
        if let metadata = try? await asset.load(.commonMetadata),
           let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierArtist).first {
            artist = (try? await item.load(.stringValue)) ?? ""
        }
        let id = identifier(url.path)
        return LocalFile(
            id: id, url: url, title: url.deletingPathExtension().lastPathComponent,
            duration: duration.isFinite ? duration : 0, sizeBytes: Int64(values?.fileSize ?? 0),
            dateAdded: values?.addedToDirectoryDate ?? values?.creationDate ?? .distantPast,
            width: Int(size.width), height: Int(size.height),
            folderId: url.deletingLastPathComponent().path, artist: artist,
            thumbnailURL: await thumbnail(asset, id: id, duration: duration))
    }

    /// FNV-1a, kept positive: the same path always gives the same id.
    private nonisolated static func identifier(_ path: String) -> Int64 {
        let hash = path.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        return Int64(hash >> 1)
    }

    /// A frame a tenth of the way in, kept in Caches.
    private nonisolated static func thumbnail(_ asset: AVURLAsset, id: Int64, duration: Double) async -> URL? {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow/LocalThumbnails", isDirectory: true)
        let file = folder.appendingPathComponent("\(id).jpg")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        let at = CMTime(seconds: duration.isFinite ? duration / 10 : 0, preferredTimescale: 600)
        guard let image = try? await generator.image(at: at).image,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [:]),
              (try? data.write(to: file)) != nil else { return nil }
        return file
    }
}
