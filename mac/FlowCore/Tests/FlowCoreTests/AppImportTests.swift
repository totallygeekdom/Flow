import Foundation
import SQLite3
import XCTest
@testable import FlowCore

/// Every file and record here is made up.
final class AppImportTests: XCTestCase {
    private func video(_ id: String) -> Video { Video(id: id, title: "Video \(id)", channelName: "Maker") }

    private func watch(_ id: String, at seconds: TimeInterval) -> HistoryEntry {
        HistoryEntry(video: video(id), watchedAt: Date(timeIntervalSince1970: seconds))
    }

    func testAddsWithoutReplacing() {
        var library = LibraryData()
        library.subscriptions = [Channel(id: "UC1", name: "Here")]
        var mine = watch("a", at: 100)
        mine.progress = 0.5
        library.history = [mine, watch("ad", at: 90), watch("watched-ad", at: 80)]
        library.history[2].progress = 0.2
        library.liked = [video("kept")]
        library.dislikedVideoIds = ["no"]
        library.watchLater = [video("later")]
        library.userPlaylists = [UserPlaylist(id: "yt_takeout_1", name: "Trips", videos: [video("a")])]

        var imported = ImportedData()
        imported.channels = [
            Channel(id: "UC1", name: "Other name", thumbnailURL: URL(string: "https://example.com/p.jpg")),
            Channel(id: "UC2", name: "New"),
        ]
        imported.history = [watch("a", at: 500), watch("b", at: 200)]
        imported.liked = [video("kept"), video("no"), video("new")]
        imported.adVideoIds = ["ad", "watched-ad"]
        imported.playlists = [
            ImportedPlaylist(id: "watch_later", name: "Watch Later", isWatchLater: true, videos: [video("later"), video("x")]),
            ImportedPlaylist(id: "yt_takeout_1", name: "Trips", videos: [video("a"), video("b")]),
            ImportedPlaylist(id: "yt_takeout_2", name: "Food", description: "From a test", videos: [video("c")]),
        ]
        imported.music = 2
        let summary = library.add(imported)

        XCTAssertEqual(library.subscriptions.map(\.id), ["UC2", "UC1"])
        XCTAssertEqual(library.subscriptions[1].name, "Here")
        XCTAssertNotNil(library.subscriptions[1].thumbnailURL)
        XCTAssertEqual(library.history.map(\.id), ["b", "a", "watched-ad"])
        XCTAssertEqual(library.history[1].progress, 0.5)
        XCTAssertEqual(library.liked.map(\.id), ["kept", "new"])
        XCTAssertEqual(library.watchLater.map(\.id), ["later", "x"])
        XCTAssertEqual(library.userPlaylists.map(\.name), ["Food", "Trips"])
        XCTAssertEqual(library.userPlaylists[1].videos.map(\.id), ["a", "b"])
        XCTAssertEqual(summary.subscriptions, 1)
        XCTAssertEqual(summary.history, 1)
        XCTAssertEqual(summary.liked, 1)
        XCTAssertEqual(summary.watchLater, 1)
        XCTAssertEqual(summary.playlists, 2)
        XCTAssertEqual(summary.playlistVideos, 2)
        XCTAssertEqual(summary.removedAds, 1)
        XCTAssertTrue(summary.message.contains("2 music items"))

        // The same file again adds nothing.
        let again = library.add(imported)
        XCTAssertTrue(again.message.hasPrefix("Nothing new"))
        XCTAssertEqual(imported.parts, [.subscriptions, .history, .liked, .watchLater, .playlists])
    }

    func testAFullHistoryKeepsWhatItHad() {
        var library = LibraryData()
        library.history = (0..<LibraryData.maxHistory - 1).map { watch("here\($0)", at: TimeInterval($0)) }
        var imported = ImportedData()
        imported.history = [watch("older", at: 1), watch("newer", at: 10_000)]
        let summary = library.add(imported)
        XCTAssertEqual(library.history.count, LibraryData.maxHistory)
        XCTAssertEqual(library.history.first?.id, "newer")
        XCTAssertEqual(summary.history, 1)
        XCTAssertEqual(summary.historyLeftOut, 1)
    }

    func testFillsInBlankVideos() {
        var library = LibraryData()
        library.watchLater = [Video(id: "a", title: "", channelName: "")]
        library.userPlaylists = [UserPlaylist(id: "p", name: "P", videos: [Video(id: "a", title: "Mine", channelName: "")])]
        library.fillIn(["a": MissingVideoDetails(title: "Found", channelName: "Maker", channelId: "UC1", duration: 60)])
        XCTAssertEqual(library.watchLater[0].title, "Found")
        XCTAssertEqual(library.watchLater[0].duration, 60)
        XCTAssertEqual(library.userPlaylists[0].videos[0].title, "Mine")
        XCTAssertEqual(library.userPlaylists[0].videos[0].channelId, "UC1")
    }

    func testReadsNewPipeDatabase() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("made-up-\(UUID().uuidString).db")
        defer { try? FileManager.default.removeItem(at: file) }
        var database: OpaquePointer?
        XCTAssertEqual(sqlite3_open(file.path, &database), SQLITE_OK)
        let script = """
            CREATE TABLE streams(uid INTEGER PRIMARY KEY, url TEXT, title TEXT, duration INTEGER,
                uploader TEXT, uploader_url TEXT, thumbnail_url TEXT);
            CREATE TABLE stream_history(stream_id INTEGER, access_date INTEGER);
            CREATE TABLE stream_state(stream_id INTEGER, progress_time INTEGER);
            CREATE TABLE playlists(uid INTEGER PRIMARY KEY, name TEXT);
            CREATE TABLE playlist_stream_join(playlist_id INTEGER, stream_id INTEGER, join_index INTEGER);
            INSERT INTO streams VALUES(1, 'https://www.youtube.com/watch?v=aaaaaaaaaaa', 'One', 90, 'Maker', NULL, NULL);
            INSERT INTO streams VALUES(2, 'https://youtu.be/bbbbbbbbbbb', 'Two', 10, 'Maker', '', '');
            INSERT INTO stream_history VALUES(1, 1000);
            INSERT INTO stream_history VALUES(2, 2000);
            INSERT INTO stream_state VALUES(1, 45000);
            INSERT INTO playlists VALUES(7, 'Trips');
            INSERT INTO playlist_stream_join VALUES(7, 1, 1);
            INSERT INTO playlist_stream_join VALUES(7, 2, 0);
            """
        XCTAssertEqual(sqlite3_exec(database, script, nil, nil, nil), SQLITE_OK)
        sqlite3_close(database)

        let reader = NewPipeDatabase(file: file)
        let watches = try reader.watches()
        XCTAssertEqual(watches.map(\.title), ["Two", "One"])
        XCTAssertEqual(watches[1].positionMs, 45000)
        XCTAssertEqual(watches[1].accessed, .milliseconds(1000))
        XCTAssertEqual(watches[1].uploaderURL, "")
        let lists = try reader.playlists()
        XCTAssertEqual(lists.map(\.name), ["Trips"])
        XCTAssertEqual(lists[0].urls, ["https://youtu.be/bbbbbbbbbbb", "https://www.youtube.com/watch?v=aaaaaaaaaaa"])
        XCTAssertThrowsError(try NewPipeDatabase(file: URL(fileURLWithPath: "/dev/null")).watches())
    }
}
