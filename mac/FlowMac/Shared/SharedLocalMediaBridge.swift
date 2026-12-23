import FlowShared
import Foundation

/// What you chose to see on the Local media page.
struct LocalChoice: Equatable {
    var query = ""
    /// Android's enum names.
    var sort = "DATE_ADDED"
    var length = "ANY"
    var quality = "ANY"
    var portraitOnly = false
    var unwatchedOnly = false
    var foldersView = false
    var openFolderId: String?
}

struct LocalState {
    struct Folder: Identifiable {
        let id: String
        let name: String
        let count: Int
        let sizeBytes: Int64
        let coverId: Int64
    }

    var items: [LocalFile] = []
    var totalCount = 0
    var folders: [Folder] = []
    var listsFolders = false
    var continueWatching: [LocalFile] = []
    var hiddenCount = 0
    var newIds: Set<Int64> = []
    var isFiltering = false
}

/// Android's hiding, filtering, sorting and grouping of local files (mac/SharedCore's FlowLocalMedia).
enum LocalRules {
    /// [played] maps a `local_` id to how far it got (0 to 1) and when.
    static func state(_ files: [LocalFile], choice: LocalChoice, hidden: [String],
                      played: [String: (fraction: Double, at: Foundation.Date)]) -> LocalState {
        let shared = FlowLocalMedia.shared.state(
            files: files.map { file in
                SharedLocalFile(
                    id: file.id, title: file.title, fileName: file.url.lastPathComponent,
                    durationMs: Int64(file.duration * 1000), sizeBytes: file.sizeBytes,
                    dateAddedMs: Int64(file.dateAdded.timeIntervalSince1970 * 1000),
                    width: Int32(file.width), height: Int32(file.height),
                    folderId: file.folderId, folderName: file.folderName, artist: file.artist)
            },
            choice: SharedLocalChoice(
                query: choice.query, sort: choice.sort, length: choice.length, quality: choice.quality,
                portraitOnly: choice.portraitOnly, unwatchedOnly: choice.unwatchedOnly,
                foldersView: choice.foldersView, openFolderId: choice.openFolderId, hiddenFolderIds: hidden),
            played: played.map { id, value in
                SharedLocalPlayed(mediaId: id, fraction: Float(value.fraction),
                                  lastPlayedMs: Int64(value.at.timeIntervalSince1970 * 1000))
            },
            nowMs: Int64(Foundation.Date().timeIntervalSince1970 * 1000))
        let byId = Dictionary(files.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return LocalState(
            items: shared.items.compactMap { byId[$0.int64Value] },
            totalCount: Int(shared.totalCount),
            folders: shared.folders.map {
                LocalState.Folder(id: $0.id, name: $0.name, count: Int($0.count), sizeBytes: $0.sizeBytes,
                                  coverId: $0.coverId)
            },
            listsFolders: shared.listsFolders,
            continueWatching: shared.continueWatching.compactMap { byId[$0.int64Value] },
            hiddenCount: Int(shared.hiddenCount),
            newIds: Set(shared.newIds.map(\.int64Value)),
            isFiltering: shared.isFiltering)
    }
}
