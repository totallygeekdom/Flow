import AppKit
import FlowCore
import Foundation
import Network
import UserNotifications

/// The download queue and the list of what's been saved, as in Android Flow: a few downloads at a
/// time, which can be paused and resumed, and which wait and retry when the network drops.
@MainActor
@Observable
final class DownloadManager {
    struct Item: Identifiable, Codable, Hashable {
        var id: String          // the video id
        var title: String
        var channelName: String
        var path: String
        var date: Date
        // Downloads made by earlier versions don't have these.
        var audioOnly: Bool?
        var quality: String?
        var duration: Double?
        var thumbnail: URL?
        var subtitlePath: String?
        var channelId: String?

        var video: Video {
            Video(id: id, title: title, channelName: channelName, channelId: channelId, duration: duration,
                  thumbnailURL: thumbnail ?? URL(string: "https://i.ytimg.com/vi/\(id)/mqdefault.jpg"))
        }

        var fileSize: Int {
            (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
        }
    }

    /// A download that hasn't finished. `status` uses Android's names.
    struct Job: Identifiable, Codable, Hashable {
        var video: Video
        var request: DownloadRequest
        var status = "PENDING"
        var error: String?
        var fraction = 0.0
        var id: String { video.id }
    }

    enum State: Equatable {
        case queued
        case waiting(String)
        case preparing
        case downloading(Double)    // 0...1
        case paused(Double)
        case finishing
        case failed(String)
    }

    /// A downloaded playlist: which of its videos were taken, and which were left out.
    struct Collection: Identifiable, Codable, Hashable {
        var id: String          // the playlist id
        var title: String
        var videoIds: [String]
        var excluded: Set<String> = []
        /// A `DownloadBatchQuality` name, used again for videos added later.
        var quality: String
    }

    private struct Saved: Codable {
        var items: [Item] = []
        var jobs: [Job]?
        var collections: [Collection]?
        /// New uploads held until the network isn't metered.
        var pendingUploads: [Video]?
    }

    private(set) var items: [Item]
    private(set) var jobs: [Job]
    private(set) var collections: [Collection]
    @ObservationIgnored private var pendingUploads: [Video]
    /// Videos whose automatic download you undid; not asked for again until the next launch.
    @ObservationIgnored private var declined: Set<String> = []
    /// The video whose download sheet is open.
    var sheetVideo: Video?
    /// The video whose page shows those choices beside it, so no sheet goes over the window.
    var panelHost: String?
    private var finishing: Set<String> = []
    private var started: Set<String> = []
    private var waitingText: [String: String] = [:]
    private var online = true
    private var metered = false
    @ObservationIgnored private var running: [String: (token: UUID, task: Task<Void, Never>)] = [:]
    /// Cancelled tasks that may still be writing their files.
    @ObservationIgnored private var stopping: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var retry: Task<Void, Never>?
    @ObservationIgnored private let waits = DownloadRetryWaits()
    @ObservationIgnored private let store = JSONFileStore<Saved>(filename: "downloads.json", directory: ProfileStorage.base)
    @ObservationIgnored private let monitor = NWPathMonitor()

    init() {
        DownloadFolder.openRemembered()
        let saved = store.load()
        items = saved?.items ?? []
        collections = saved?.collections ?? []
        pendingUploads = saved?.pendingUploads ?? []
        // Whatever was downloading when the app quit goes back in the queue.
        jobs = (saved?.jobs ?? []).map {
            var job = $0
            if job.status == "DOWNLOADING" { job.status = "PENDING" }
            return job
        }
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            let metered = path.isExpensive
            Task { @MainActor in self?.networkChanged(online: online, metered: metered) }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    // MARK: Asking

    var activeIDs: [String] { jobs.map(\.id) }

    func isDownloaded(_ videoId: String) -> Bool {
        items.contains { $0.id == videoId && FileManager.default.fileExists(atPath: $0.path) }
    }

    /// The files to play instead of streaming, when the video is saved.
    func copy(of videoId: String) -> DownloadedCopy? {
        guard let item = items.first(where: { $0.id == videoId }),
              FileManager.default.fileExists(atPath: item.path) else { return nil }
        let subtitle = item.subtitlePath.flatMap { FileManager.default.fileExists(atPath: $0) ? URL(fileURLWithPath: $0) : nil }
        return DownloadedCopy(file: URL(fileURLWithPath: item.path), subtitle: subtitle)
    }

    func state(of videoId: String) -> State? {
        guard let job = jobs.first(where: { $0.id == videoId }) else { return nil }
        switch job.status {
        case "PAUSED": return .paused(job.fraction)
        case "FAILED": return .failed(job.error ?? "The download failed.")
        case "DOWNLOADING":
            if finishing.contains(videoId) { return .finishing }
            return started.contains(videoId) ? .downloading(job.fraction) : .preparing
        default:
            if let text = waitingText[videoId] { return .waiting(text) }
            return .queued
        }
    }

    // MARK: Starting

    /// The Download button: opens the sheet, or with "Ask every time" off, downloads straight
    /// away at your download quality.
    func start(_ video: Video) {
        if UserDefaults.standard.object(forKey: "downloadAskEveryTime") as? Bool ?? true {
            sheetVideo = video
        } else {
            let setting = UserDefaults.standard.string(forKey: "defaultDownloadQuality") ?? "720p"
            enqueue(video, DownloadRequest(height: Int(setting.dropLast()) ?? 720))
        }
    }

    /// Queues a download, replacing any earlier one of the same video.
    func enqueue(_ video: Video, _ request: DownloadRequest) {
        if let job = jobs.first(where: { $0.id == video.id }), job.status != "FAILED" { return }
        discard(video.id)
        jobs.append(Job(video: video, request: request))
        askToNotify()
        save()
        pump()
    }

    // MARK: Controlling

    func pause(_ videoId: String) {
        update(videoId) { $0.status = "PAUSED" }
        stop(videoId)
        waits.clear(videoId)
        save()
        pump()
    }

    func resume(_ videoId: String) {
        update(videoId) { $0.status = "PENDING"; $0.error = nil }
        waits.clear(videoId)
        waitingText[videoId] = nil
        save()
        pump()
    }

    func retry(_ video: Video) { resume(video.id) }

    func cancel(_ videoId: String) {
        discard(videoId)
        save()
        pump()
    }

    func cancelAll() {
        jobs.map(\.id).forEach(discard)
        save()
    }

    func reveal(_ videoId: String) {
        guard let item = items.first(where: { $0.id == videoId }) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
    }

    func open(_ item: Item) { NSWorkspace.shared.open(URL(fileURLWithPath: item.path)) }

    /// Takes finished downloads out of the list and moves their files to the Trash. Returns Undo,
    /// which puts both back.
    @discardableResult
    func remove(_ ids: Set<String>) -> () -> Void {
        let gone = items.filter { ids.contains($0.id) }
        var moved: [(from: URL, to: URL)] = []
        for item in gone {
            for path in [item.path, item.subtitlePath].compactMap({ $0 }) {
                let file = URL(fileURLWithPath: path)
                var trashed: NSURL?
                try? FileManager.default.trashItem(at: file, resultingItemURL: &trashed)
                if let trashed = trashed as URL? { moved.append((file, trashed)) }
            }
        }
        items.removeAll { ids.contains($0.id) }
        // Deleting one video of a downloaded playlist leaves it out from then on.
        var excluded: [String: Set<String>] = [:]
        for index in collections.indices {
            let fresh = ids.intersection(collections[index].videoIds).subtracting(collections[index].excluded)
            collections[index].excluded.formUnion(fresh)
            excluded[collections[index].id] = fresh
        }
        save()
        return { [weak self] in
            guard let self else { return }
            for file in moved { try? FileManager.default.moveItem(at: file.to, to: file.from) }
            items.append(contentsOf: gone.filter { item in !self.items.contains { $0.id == item.id } })
            items.sort { $0.date > $1.date }
            for index in collections.indices {
                collections[index].excluded.subtract(excluded[collections[index].id] ?? [])
            }
            save()
        }
    }

    // MARK: Earlier downloads

    private(set) var isSearchingFiles = false
    @ObservationIgnored private var hasScanned = false

    /// The Downloads page looks once a launch, as Android's does.
    func findEarlierOnce() async -> Int {
        hasScanned ? 0 : await findEarlier()
    }

    /// Records the media files in the download folders that aren't listed; how many there were.
    /// A download whose file had gone missing is pointed at the one found.
    func findEarlier() async -> Int {
        guard !isSearchingFiles else { return 0 }
        isSearchingFiles = true
        hasScanned = true
        defer { isSearchingFiles = false }
        let folders = [DownloadFolder.current, DownloadFolder.standard]
        let found = await Task.detached { DownloadRecovery.files(in: folders) }.value
        var recovered = 0
        for url in found {
            let known = Set(items.map { URL(fileURLWithPath: $0.path).standardizedFileURL.path })
            guard !known.contains(url.standardizedFileURL.path),
                  let item = await DownloadRecovery.item(for: url) else { continue }
            if let index = items.firstIndex(where: { $0.id == item.id }) {
                // A second copy of a video that is still there stays unlisted.
                guard !FileManager.default.fileExists(atPath: items[index].path) else { continue }
                items[index].path = item.path
            } else if jobs.contains(where: { $0.id == item.id }) {
                continue
            } else {
                items.append(item)
            }
            recovered += 1
        }
        if recovered > 0 {
            items.sort { $0.date > $1.date }
            save()
        }
        return recovered
    }

    // MARK: Playlists

    func collection(_ id: String) -> Collection? { collections.first { $0.id == id } }

    /// Videos on the playlist that weren't there when it was downloaded.
    func newVideos(in id: String, from videos: [Video]) -> [Video] {
        guard let collection = collection(id) else { return [] }
        let known = Set(collection.videoIds)
        return videos.filter { !known.contains($0.id) }
    }

    /// Queues a whole playlist, skipping what's already saved or waiting.
    func downloadPlaylist(id: String, title: String, videos: [Video], quality: DownloadBatchQuality) {
        guard !videos.isEmpty else { return }
        var collection = collection(id) ?? Collection(id: id, title: title, videoIds: [], quality: quality.rawValue)
        collection.title = title
        collection.quality = quality.rawValue
        let listed = videos.map(\.id)
        collection.videoIds = listed + collection.videoIds.filter { !listed.contains($0) }
        collection.excluded.subtract(listed)
        collections.removeAll { $0.id == id }
        collections.insert(collection, at: 0)
        videos.forEach { queueQuietly($0, quality.request) }
        save()
        pump()
    }

    /// Forgets a downloaded playlist and moves its videos to the Trash, except those another
    /// downloaded playlist also has.
    /// With `deleteFiles` off, only the playlist is forgotten; its videos stay downloaded.
    func removeCollection(_ id: String, deleteFiles: Bool = true) {
        guard let gone = collection(id) else { return }
        collections.removeAll { $0.id == id }
        guard deleteFiles else { return save() }
        let kept = Set(collections.flatMap(\.videoIds))
        let ids = Set(gone.videoIds).subtracting(kept)
        ids.forEach(discard)
        remove(ids)
        pump()
    }

    /// Android's "Download new items in downloaded playlists" (off by default).
    func playlistChanged(id: String, videos: [Video]) {
        guard UserDefaults.standard.bool(forKey: "autoDownloadPlaylistAdditions"),
              let collection = collection(id) else { return }
        let fresh = newVideos(in: id, from: videos)
        guard !fresh.isEmpty else { return }
        downloadPlaylist(id: id, title: collection.title, videos: fresh,
                         quality: DownloadBatchQuality(rawValue: collection.quality) ?? .SAME_AS_DOWNLOADS)
    }

    // MARK: Automatic

    @discardableResult
    private func queueQuietly(_ video: Video, _ request: DownloadRequest) -> Bool {
        guard !isDownloaded(video.id), !jobs.contains(where: { $0.id == video.id && $0.status != "FAILED" }) else { return false }
        discard(video.id)
        jobs.append(Job(video: video, request: request))
        askToNotify()
        return true
    }

    /// Android's "Download videos you open". True when it queued one.
    func autoDownloadOpened(_ video: Video) -> Bool {
        let mode = UserDefaults.standard.string(forKey: "autoDownloadOpenedVideos") ?? "OFF"
        guard mode != "OFF", mode != "WIFI" || (online && !metered), !declined.contains(video.id),
              queueQuietly(video, DownloadBatchQuality.SAME_AS_DOWNLOADS.request) else { return false }
        save()
        pump()
        return true
    }

    /// Undoes an automatic download.
    func decline(_ videoId: String) {
        declined.insert(videoId)
        cancel(videoId)
    }

    /// Android's "New uploads from channels": call with uploads that have just appeared.
    func deliver(newUploads: [Video]) {
        pendingUploads += newUploads.filter { video in !pendingUploads.contains { $0.id == video.id } }
        pendingUploads = Array(pendingUploads.suffix(200))
        queuePendingUploads()
    }

    private func queuePendingUploads() {
        let defaults = UserDefaults.profile
        guard !pendingUploads.isEmpty else { return }
        guard UserDefaults.standard.bool(forKey: "channelAutoDownloadEnabled") else {
            pendingUploads = []
            save()
            return
        }
        if UserDefaults.standard.object(forKey: "channelAutoDownloadWifiOnly") as? Bool ?? true, metered || !online {
            save()
            return
        }
        let channels = Set(defaults.stringArray(forKey: "autoDownloadChannels") ?? [])
        let shorts = UserDefaults.standard.bool(forKey: "channelAutoDownloadShorts")
        let quality = DownloadBatchQuality(rawValue: UserDefaults.standard.string(forKey: "channelAutoDownloadQuality") ?? "") ?? .SAME_AS_DOWNLOADS
        for video in pendingUploads where channels.contains(video.channelId ?? "") && (shorts || !video.isShort) {
            queueQuietly(video, quality.request)
        }
        pendingUploads = []
        save()
        pump()
    }

    // MARK: The queue

    private var wifiOnly: Bool { UserDefaults.standard.bool(forKey: "downloadOverWifiOnly") }

    /// Starts what Android's plan says should be running.
    func pump() {
        let pending = jobs.filter { $0.status == "PENDING" }.map(\.id)
        let blocked = !online ? "Waiting for network" : wifiOnly && metered ? "Waiting for Wi-Fi" : nil
        for id in pending { waitingText[id] = blocked ?? (waits.held.contains(id) ? "Waiting to retry" : nil) }
        retry?.cancel()
        if let delay = waits.nextRetry {
            retry = Task { [weak self] in
                try? await Task.sleep(for: delay + .milliseconds(100))
                if !Task.isCancelled { self?.pump() }
            }
        }
        guard blocked == nil else { return }
        let limit = UserDefaults.standard.object(forKey: "concurrentDownloads") as? Int ?? 3
        let start = DownloadRules.toStart(queue: jobs.map { ($0.id, $0.status) }, running: Set(running.keys),
                                          limit: min(max(limit, 1), 5), held: waits.held)
        start.forEach(run)
    }

    private func run(_ videoId: String) {
        guard let job = jobs.first(where: { $0.id == videoId }) else { return }
        update(videoId) { $0.status = "DOWNLOADING" }
        waitingText[videoId] = nil
        let token = UUID()
        let previous = stopping.removeValue(forKey: videoId)
        let scratch = Self.scratch(videoId)
        let folder = DownloadFolder.current
        let threads = UserDefaults.standard.object(forKey: "downloadThreads") as? Int ?? 3
        let task = Task { [weak self] in
            await previous?.value
            do {
                let files = try await DownloadTransfer.run(
                    video: job.video, request: job.request, scratch: scratch, folder: folder,
                    pieces: min(max(threads, 1), 8),
                    progress: { fraction in Task { @MainActor in self?.progressed(videoId, token, fraction) } },
                    finishing: { Task { @MainActor in self?.joining(videoId, token) } })
                self?.finished(job, token, files)
            } catch {
                self?.failed(videoId, token, error)
            }
        }
        running[videoId] = (token, task)
        save()
    }

    private func isCurrent(_ videoId: String, _ token: UUID) -> Bool { running[videoId]?.token == token }

    private func progressed(_ videoId: String, _ token: UUID, _ fraction: Double) {
        guard isCurrent(videoId, token) else { return }
        started.insert(videoId)
        waits.clear(videoId)
        update(videoId) { $0.fraction = fraction }
    }

    private func joining(_ videoId: String, _ token: UUID) {
        if isCurrent(videoId, token) { finishing.insert(videoId) }
    }

    private func finished(_ job: Job, _ token: UUID, _ files: DownloadedFiles) {
        guard isCurrent(job.id, token) else {
            // Cancelled while the last bytes were being written.
            for url in [files.file, files.subtitle].compactMap({ $0 }) { try? FileManager.default.removeItem(at: url) }
            return
        }
        forget(job.id)
        jobs.removeAll { $0.id == job.id }
        items.removeAll { $0.id == job.id }
        let video = job.video
        items.insert(Item(id: video.id, title: video.title, channelName: video.channelName, path: files.file.path,
                          date: Date(), audioOnly: job.request.audioOnly, quality: files.quality,
                          duration: video.duration, thumbnail: video.thumbnailURL,
                          subtitlePath: files.subtitle?.path, channelId: video.channelId), at: 0)
        save()
        notify(video.title, "Download complete", path: files.file.path)
        pump()
    }

    private func failed(_ videoId: String, _ token: UUID, _ error: Error) {
        // A pause or cancel has already set the state.
        guard isCurrent(videoId, token) else { return }
        forget(videoId)
        let full = (error as? CocoaError)?.code == .fileWriteOutOfSpace
        if (full || error is URLError) && waits.hold(videoId, forStorage: full) {
            update(videoId) { $0.status = "PENDING" }
        } else {
            let message = full ? "Not enough free space" : error.localizedDescription
            update(videoId) { $0.status = "FAILED"; $0.error = message }
            notify(jobs.first { $0.id == videoId }?.video.title ?? "Video", message, path: nil)
        }
        save()
        pump()
    }

    private func networkChanged(online: Bool, metered: Bool) {
        let cameBack = online && !self.online
        self.online = online
        self.metered = metered
        if cameBack { jobs.forEach { waits.clear($0.id) } }
        queuePendingUploads()
        if wifiOnly && metered {
            for id in Array(running.keys) {
                update(id) { $0.status = "PENDING" }
                stop(id)
            }
        }
        pump()
    }

    private func forget(_ videoId: String) {
        running[videoId] = nil
        started.remove(videoId)
        finishing.remove(videoId)
    }

    private func stop(_ videoId: String) {
        guard let task = running[videoId]?.task else { return }
        task.cancel()
        stopping[videoId] = task
        forget(videoId)
    }

    /// Drops a job and its half-finished files.
    private func discard(_ videoId: String) {
        stop(videoId)
        waits.clear(videoId)
        waitingText[videoId] = nil
        jobs.removeAll { $0.id == videoId }
        let task = stopping.removeValue(forKey: videoId)
        let scratch = Self.scratch(videoId)
        if let task {
            stopping[videoId] = Task {
                await task.value
                try? FileManager.default.removeItem(at: scratch)
            }
        } else {
            try? FileManager.default.removeItem(at: scratch)
        }
    }

    /// Half-finished files live here, so they survive quitting the app.
    private static func scratch(_ videoId: String) -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow/partial-downloads/\(videoId)", isDirectory: true)
    }

    private func update(_ videoId: String, _ change: (inout Job) -> Void) {
        if let index = jobs.firstIndex(where: { $0.id == videoId }) { change(&jobs[index]) }
    }

    private func save() {
        try? store.save(Saved(items: items, jobs: jobs, collections: collections, pendingUploads: pendingUploads))
    }

    // MARK: Notifications

    private var notificationsOn: Bool { UserDefaults.standard.object(forKey: "notifDownloadsEnabled") as? Bool ?? true }

    private func askToNotify() {
        guard notificationsOn else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func notify(_ title: String, _ body: String, path: String?) {
        guard notificationsOn else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if let path { content.userInfo = ["path": path] }
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}
