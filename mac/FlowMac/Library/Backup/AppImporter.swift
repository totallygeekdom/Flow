import FlowCore
import FlowShared
import Foundation

/// Imports from other apps. The shared engine reads the files with Android's rules, and what it
/// finds is added to the library; nothing already here is replaced. Each can be undone.
extension BackupImporter {
    /// What the files held: the library's share, and what the rest of the app learns from.
    fileprivate struct Found {
        var data = ImportedData()
        var watches: [SharedImportWatch] = []
        var likes: [SharedImportLike] = []
        var searches: [SharedImportSearch] = []
        /// Subscriptions that need their picture looked up.
        var needingPicture: Set<String> = []
    }

    func runImport(_ kind: AppImportKind, urls: [URL], library: LibraryModel) async {
        guard !urls.isEmpty, !isWorking else { return }
        isWorking = true
        progress = "Reading…"
        errorMessage = nil
        defer {
            isWorking = false
            progress = nil
        }
        // The sandbox only lets us read files you pick, and only between these calls.
        let allowed = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { allowed.forEach { $0.stopAccessingSecurityScopedResource() } }
        do {
            var found = try await read(kind, urls: urls, library: library)
            await lookUpPictures(&found, library: library)
            try await save(found, kind: kind, library: library)
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    private func read(_ kind: AppImportKind, urls: [URL], library: LibraryModel) async throws -> Found {
        let reader = FlowImport.shared
        let url = urls[0]
        switch kind {
        case .takeout:
            return try await readTakeout(urls)
        case .youTubeSubscriptions:
            var found = Found(try await reader.youTubeSubscriptions(text: Self.text(url)))
            found.needingPicture = Set(found.data.channels.map(\.id))
            return found
        case .libreTubeSubscriptions:
            var found = Found(try await reader.libreTubeSubscriptions(text: Self.text(url)))
            found.needingPicture = Set(found.data.channels.filter { $0.thumbnailURL == nil }.map(\.id))
            return found
        case .youTubeHistory, .freeTubeHistory:
            return Found(try await reader.watchHistory(text: Self.text(url)))
        case .youTubeLikes:
            let text = try await Task.detached { () -> String in
                let data = try Data(contentsOf: url, options: .mappedIfSafe)
                guard data.starts(with: Array("PK".utf8)) else { return String(decoding: data, as: UTF8.self) }
                let zip = try ZipArchive(data: data)
                let entry = zip.names.sorted().first { FlowImport.shared.isLikesEntry(name: $0) }
                return String(decoding: try entry.flatMap { try zip.data(for: $0) } ?? Data("[]".utf8), as: UTF8.self)
            }.value
            return Found(try await reader.likes(text: text))
        case .youTubePlaylist, .watchLater:
            return Found(try await reader.playlistCsv(
                fileName: url.lastPathComponent, text: Self.text(url), watchLater: kind == .watchLater))
        case .libreTubeHistory:
            // Dated before what's here, so nothing of your own history is overwritten.
            let oldest = library.data.history.map(\.watchedAt).min() ?? .now
            return Found(try await reader.libreTubeHistory(text: Self.text(url),
                                                          newestMs: Int64(oldest.timeIntervalSince1970 * 1000) - 1))
        case .libreTubePlaylists:
            return Found(try await reader.libreTubePlaylists(text: Self.text(url)))
        case .newPipeSubscriptions:
            var found = Found()
            found.data.channels = try await library.subscriptions.readNewPipeExport(Self.text(url)) { done, total in
                Task { @MainActor [weak self] in self?.report("Looking up channels", done, total) }
            }
            return found
        case .newPipeHistory:
            return Self.history(try await Self.newPipeRows(url) { try $0.watches() })
        case .newPipePlaylists:
            return try Self.playlists(try await Self.newPipeRows(url) { try $0.playlists() })
        }
    }

    // MARK: Takeout

    private func readTakeout(_ urls: [URL]) async throws -> Found {
        let takeout = FlowImport.shared.takeout()
        for url in urls {
            let zip = try await Task.detached { try ZipArchive(data: Data(contentsOf: url, options: .mappedIfSafe)) }.value
            let names = zip.names.sorted().filter { takeout.wants(name: $0) }
            for (index, name) in names.enumerated() {
                report("Reading \(url.lastPathComponent)", index + 1, names.count)
                let text = try await Task.detached {
                    String(decoding: try zip.data(for: name) ?? Data(), as: UTF8.self)
                }.value
                try await takeout.add(name: name, text: text)
            }
        }
        var found = Found(try await takeout.result())
        found.needingPicture = Set(found.data.channels.map(\.id))
        return found
    }

    // MARK: NewPipe

    /// Runs `query` on a copy of the database, taken out of the backup zip if that's what was picked.
    private static func newPipeRows<Rows: Sendable>(
        _ url: URL, _ query: @escaping @Sendable (NewPipeDatabase) throws -> Rows
    ) async throws -> Rows {
        try await Task.detached { () -> Rows in
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("newpipe-\(UUID().uuidString).db")
            defer { try? FileManager.default.removeItem(at: copy) }
            var data = try Data(contentsOf: url, options: .mappedIfSafe)
            if data.starts(with: Array("PK".utf8)) {
                let zip = try ZipArchive(data: data)
                guard let entry = zip.names.sorted().first(where: NewPipeDatabase.isDatabaseEntry),
                      let database = try zip.data(for: entry)
                else { throw NewPipeDatabase.DatabaseError() }
                data = database
            }
            try data.write(to: copy)
            return try query(NewPipeDatabase(file: copy))
        }.value
    }

    private static func history(_ rows: [NewPipeDatabase.Watch]) -> Found {
        let reader = FlowImport.shared
        let now = Int(Date.now.timeIntervalSince1970 * 1000)
        var found = Found()
        for row in rows {
            guard let id = reader.videoId(url: row.url), !row.title.isEmpty else { continue }
            let duration = Int64(max(0, row.durationSeconds)) * 1000
            var position = Int64(max(0, row.positionMs))
            if duration > 0 { position = min(position, duration) }
            let watched: Int? = switch row.accessed {
            case .milliseconds(let value)?: value
            case .text(let text)?: Int(text) ?? milliseconds(from: text)
            case nil: nil
            }
            found.watches.append(SharedImportWatch(
                videoId: id, title: row.title, channelName: row.uploader,
                channelId: reader.channelId(url: row.uploaderURL),
                thumbnailUrl: row.thumbnailURL.isEmpty ? reader.thumbnailUrl(videoId: id) : row.thumbnailURL,
                positionMs: position, durationMs: duration,
                watchedAtMs: Int64(watched ?? now - found.watches.count), isMusic: false))
        }
        found.data.history = found.watches.map(Self.entry)
        return found
    }

    private static func milliseconds(from text: String) -> Int? {
        let formatter = ISO8601DateFormatter()
        var date = formatter.date(from: text)
        if date == nil {
            formatter.formatOptions.insert(.withFractionalSeconds)
            date = formatter.date(from: text)
        }
        return date.map { Int($0.timeIntervalSince1970 * 1000) }
    }

    private static func playlists(_ lists: [NewPipeDatabase.List]) throws -> Found {
        let reader = FlowImport.shared
        let stamp = Int(Date.now.timeIntervalSince1970 * 1000)
        var found = Found()
        for list in lists {
            let videos = list.urls.compactMap { reader.videoId(url: $0) }.map { id in
                CoreVideo(id: id, title: "", channelName: "", thumbnailURL: URL(string: reader.thumbnailUrl(videoId: id)))
            }
            guard !videos.isEmpty else { continue }
            found.data.playlists.append(ImportedPlaylist(
                id: "newpipe_pl_\(list.id)_\(stamp)", name: list.name, description: "Imported from NewPipe", videos: videos))
        }
        if found.data.playlists.isEmpty { throw ImportFailure(code: "no_content") }
        return found
    }

    // MARK: Pictures

    /// Five at a time, as on Android. Channels already here with a picture aren't looked up again.
    private func lookUpPictures(_ found: inout Found, library: LibraryModel) async {
        let have = Set(library.data.subscriptions.filter { $0.thumbnailURL != nil }.map(\.id))
        let ids = found.needingPicture.subtracting(have).sorted()
        var pictures: [String: URL] = [:]
        await withTaskGroup(of: (String, String).self) { group in
            var waiting = ids[...]
            for id in waiting.prefix(5) { group.addTask { await (id, Self.picture(of: id)) } }
            waiting = waiting.dropFirst(5)
            var done = 0
            for await (id, picture) in group {
                done += 1
                report("Looking up channels", done, ids.count)
                if !picture.isEmpty { pictures[id] = URL(string: picture) }
                if let next = waiting.popFirst() { group.addTask { await (next, Self.picture(of: next)) } }
            }
        }
        for index in found.data.channels.indices {
            if let picture = pictures[found.data.channels[index].id] {
                found.data.channels[index].thumbnailURL = picture
            }
        }
    }

    private static func picture(of channelId: String) async -> String {
        (try? await FlowImport.shared.channelAvatar(channelId: channelId)) ?? ""
    }

    // MARK: Saving

    private func save(_ found: Found, kind: AppImportKind, library: LibraryModel) async throws {
        progress = "Saving…"
        let defaults = UserDefaults.standard
        let keepsSearches = defaults.object(forKey: "searchHistoryEnabled") as? Bool ?? true
        let searches = keepsSearches ? found.searches : []
        let oldSearches = defaults.string(forKey: "searchHistory") ?? ""

        // 1. Save how things are now. If that fails we stop, with nothing changed.
        var parts = found.data.parts
        let teaches = !found.data.channels.isEmpty || !found.watches.isEmpty || !found.likes.isEmpty
        let oldBrain = teaches ? try await SharedRecommendations.exportBrain() : nil
        if teaches { parts.insert(.recommendations) }
        let snapshot = try ImportSnapshot.save(
            in: snapshots, parts: parts, library: library.data, brainJSON: oldBrain, settings: nil, appData: nil,
            searchHistory: searches.isEmpty ? nil : oldSearches)

        // 2. The library.
        let oldLiked = Set(library.data.liked.map(\.id))
        var summary: ImportSummary
        do {
            summary = try library.add(found.data)
        } catch {
            snapshot.delete()
            throw error
        }
        undoable = snapshot

        // 3. Past searches.
        if !searches.isEmpty {
            let result = FlowImport.shared.importSearches(
                stored: oldSearches, searches: searches,
                maxSize: Int32(defaults.object(forKey: "searchHistoryMaxSize") as? Int ?? 50),
                autoDelete: defaults.bool(forKey: "searchHistoryAutoDelete"),
                retentionDays: Int32(defaults.object(forKey: "searchHistoryRetentionDays") as? Int ?? 90))
            defaults.set(result.stored, forKey: "searchHistory")
            summary.searches = Int(result.kept)
        }

        // 4. What the recommendations learn. A failure here doesn't undo the import.
        progress = "Updating recommendations…"
        if !found.data.channels.isEmpty {
            try? await FlowImport.shared.learnSubscriptions(names: found.data.channels.map(\.name))
        }
        if !found.watches.isEmpty { try? await FlowImport.shared.learnHistory(watches: found.watches) }
        // Only new likes teach.
        let added = Set(library.data.liked.map(\.id)).subtracting(oldLiked)
        let newLikes = found.likes.filter { added.contains($0.videoId) }
        if !newLikes.isEmpty { try? await FlowImport.shared.learnLikes(likes: newLikes) }
        library.refreshSharedStats()
        appSummary = summary.message
    }

    // MARK: Helpers

    private func report(_ step: String, _ done: Int, _ total: Int) {
        // A late update mustn't bring the line back after the import finished.
        if isWorking { progress = "\(step)… \(done) of \(total)" }
    }

    private static func text(_ url: URL) async throws -> String {
        try await Task.detached { String(decoding: try Data(contentsOf: url, options: .mappedIfSafe), as: UTF8.self) }.value
    }

    nonisolated fileprivate static func entry(_ watch: SharedImportWatch) -> HistoryEntry {
        let duration = TimeInterval(watch.durationMs) / 1000
        let position = TimeInterval(watch.positionMs) / 1000
        let video = CoreVideo(
            id: watch.videoId, title: watch.title, channelName: watch.channelName,
            channelId: watch.channelId.isEmpty ? nil : watch.channelId,
            duration: duration > 0 ? duration : nil, thumbnailURL: URL(string: watch.thumbnailUrl))
        var entry = HistoryEntry(
            video: video, watchedAt: Date(timeIntervalSince1970: TimeInterval(watch.watchedAtMs) / 1000),
            progress: duration > 0 ? min(1, position / duration) : 0)
        if position > 0 { entry.position = position }
        return entry
    }

    private struct ImportFailure: LocalizedError {
        let code: String
        var errorDescription: String? { code }
    }

    /// The shared engine says what was wrong with a short code.
    private static func message(for error: Error) -> String {
        switch error.localizedDescription {
        case "invalid_format": "That file isn't in a form this import reads."
        case "no_entries": "No watch history was found in that file."
        case "no_likes": "No liked videos were found in that file."
        case "no_videos": "No videos found in this CSV. Make sure it is a YouTube Takeout playlist CSV file."
        case "no_content": "Nothing to import was found."
        default: error.localizedDescription
        }
    }
}

extension BackupImporter.Found {
    /// The engine's records as the Mac's own types, with music counted and left out.
    fileprivate init(_ shared: SharedImport) {
        watches = shared.watches.filter { !$0.isMusic }
        likes = shared.likes.filter { !$0.isMusic }.sorted { $0.likedAtMs > $1.likedAtMs }
        searches = shared.searches.filter { !$0.isMusic }
        data.channels = shared.channels.map {
            CoreChannel(id: $0.id, name: $0.name.isEmpty ? $0.id : $0.name, thumbnailURL: URL(string: $0.avatarUrl))
        }
        data.history = watches.map(BackupImporter.entry)
        data.liked = likes.map {
            CoreVideo(id: $0.videoId, title: $0.title, channelName: $0.channelName,
                  channelId: $0.channelId.isEmpty ? nil : $0.channelId, thumbnailURL: URL(string: $0.thumbnailUrl))
        }
        data.playlists = shared.playlists.filter { !$0.isMusic }.map { list in
            ImportedPlaylist(
                id: list.id, name: list.name, description: list.about,
                createdAt: list.createdAtMs > 0 ? Date(timeIntervalSince1970: TimeInterval(list.createdAtMs) / 1000) : nil,
                isWatchLater: list.watchLater,
                videos: list.videos.map {
                    CoreVideo(id: $0.id, title: $0.title, channelName: "",
                          duration: $0.durationSeconds > 0 ? TimeInterval($0.durationSeconds) : nil,
                          thumbnailURL: URL(string: $0.thumbnailUrl))
                })
        }
        data.adVideoIds = shared.adVideoIds
        data.music = shared.watches.count - watches.count + shared.likes.count - likes.count + Int(shared.librarySongs)
            + shared.playlists.filter(\.isMusic).reduce(0) { $0 + $1.videos.count }
    }
}
