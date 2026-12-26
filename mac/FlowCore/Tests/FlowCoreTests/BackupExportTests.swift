import Foundation
import Testing
@testable import FlowCore

/// Everything here is made up.
struct BackupExportTests {
    private let when = Date(timeIntervalSince1970: 1_700_000_000)

    private func video(_ id: String) -> Video {
        Video(id: id, title: "Title \(id)", channelName: "Channel", channelId: "UCa", duration: 100,
              thumbnailURL: URL(string: "https://example.com/\(id).jpg"))
    }

    private func export() throws -> BackupExport {
        var library = LibraryData()
        library.subscriptions = [Channel(id: "UCa", name: "Alpha"), Channel(id: "UCb", name: "Beta")]
        library.history = [HistoryEntry(video: video("h1"), watchedAt: when, progress: 0.25)]
        library.liked = [video("l1"), video("l2")]
        library.watchLater = [video("w1"), video("w2")]
        library.userPlaylists = [
            UserPlaylist(id: "p1", name: "Mine", videos: [video("w1"), video("m1")], createdAt: when),
            UserPlaylist(id: "local", name: LibraryData.savedShortsName, videos: [video("s1")], createdAt: when),
        ]
        library.savedPlaylists = [Playlist(id: "PLx", title: "Saved one", videoCount: 3, thumbnailURL: nil)]
        library.blockedChannels = [Channel(id: "UCz", name: "Zed")]
        library.setNote("About h1", on: video("h1"), at: when)

        var export = BackupExport(library: library, date: when)
        export.settings = [
            "autoplay": false, "playbackSpeed": 1.5, "preferredQuality": "720p", "sbColor_sponsor": 0x00FF00,
            "appThemeMode": "DARK", "appPalette": "NORDIC_HORIZON", "playlistSort.p1": "DATE_ADDED",
            "channelPlaybackSpeeds": ["UCa": 2.0], "hiddenWatchActions": "a,b", "sbUserId": "secret",
        ]
        export.brainJSON = #"{"preferredTopics":["chess"],"blockedTopics":[]}"#
        export.groupsJSON = Data(#"[{"name":"Group","channelIds":"UCa,UCb"}]"#.utf8)
        export.channelChecksJSON = Data(#"{"UCa":{"subscribedAt":5,"notify":true}}"#.utf8)
        return export
    }

    @Test func importsBackOnTheMac() throws {
        let original = try export()
        let backup = try AndroidBackup(file: original.masterBackup())
        #expect(backup.brainJSON == original.brainJSON)

        let contents = BackupLibrary(backup)
        let back = contents.merged(into: LibraryData(), parts: Set(BackupPart.allCases), mode: .add).library
        #expect(back.subscriptions.map(\.id) == ["UCa", "UCb"])
        #expect(back.history.first?.position == 25)
        #expect(back.history.first?.progress == 0.25)
        #expect(back.liked.map(\.id) == ["l1", "l2"])
        #expect(back.watchLater.map(\.id) == ["w1", "w2"])
        #expect(back.userPlaylists.first { $0.id == "p1" }?.videos.map(\.id) == ["w1", "m1"])
        #expect(back.savedShortsPlaylist?.videos.map(\.id) == ["s1"])
        #expect(back.savedPlaylists.map(\.id) == ["PLx"])
        #expect(back.blockedChannels.map(\.id) == ["UCz"])
        #expect(back.videoNotes == ["h1": "About h1"])

        let settings = BackupSettings.values(from: backup.appData.settings)
        #expect(settings["autoplay"] == .bool(false))
        #expect(settings["playbackSpeed"] == .double(1.5))
        #expect(settings["preferredQuality"] == .string("720p"))
        #expect(settings["sbColor_sponsor"] == .int(0x00FF00))
        #expect(settings["appThemeMode"] == .string("DARK"))
        #expect(settings["appPalette"] == .string("NORDIC_HORIZON"))
        #expect(settings["playlistSort.p1"] == .string("DATE_ADDED"))
        #expect(settings["channelPlaybackSpeeds"] == .speeds(["UCa": 2]))
        #expect(settings["hiddenWatchActions"] == .string("a,b"))
        #expect(settings["sbUserId"] == nil)
    }

    @Test func masterBackupCarriesGroupsAndTheRecap() throws {
        var original = try export()
        original.recapJSON = #"{"version":1,"video":{"months":{}}}"#
        let backup = try AndroidBackup(file: original.masterBackup())
        #expect(backup.recapJSON == original.recapJSON)
        let groups = try #require(backup.groupsJSON)
        #expect(groups.contains("UCa,UCb"))
        // App data alone has no recap, and a library without groups has none to restore.
        #expect(try AndroidBackup(file: original.appData()).recapJSON == nil)
        #expect(try AndroidBackup(file: BackupExport(library: LibraryData()).appData()).groupsJSON == nil)
    }

    @Test func watchHistoryIsATakeoutList() throws {
        var original = try export()
        original.library.history.append(HistoryEntry(video: Video(id: "local_1", title: "File", channelName: ""), watchedAt: when))
        original.library.history.append(HistoryEntry(video: Video(id: "h2", title: "No channel", channelName: ""), watchedAt: when))
        let list = try #require(try JSONSerialization.jsonObject(with: original.watchHistoryTakeout()) as? [[String: Any]])
        #expect(list.compactMap { $0["titleUrl"] as? String } == [
            "https://www.youtube.com/watch?v=h1", "https://www.youtube.com/watch?v=h2",
        ])
        #expect(list[0]["title"] as? String == "Watched Title h1")
        #expect(list[0]["time"] as? String == "2023-11-14T22:13:20.000Z")
        // "UCa" isn't a full channel id, and no name reads as YouTube, both as on Android.
        #expect(list[1]["subtitles"] as? [[String: String]] == [["name": "YouTube", "url": "https://www.youtube.com/"]])
    }

    @Test func appDataAloneImportsToo() throws {
        let backup = try AndroidBackup(file: export().appData())
        #expect(backup.appData.subscriptions?.count == 2)
        #expect(throws: AndroidBackup.BackupError.self) { try AndroidBackup(file: Data("{}".utf8)) }
    }

    /// Android replaces these with what the file says, so nothing is better than an empty list.
    @Test func nothingIsWrittenAsNull() throws {
        let data = try BackupExport(library: LibraryData()).appData()
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        for key in ["searchHistory", "musicSearchHistory", "contentPreferences"] {
            #expect(root[key] is NSNull, "\(key)")
        }
    }

    @Test func checksum() {
        #expect(ZipWriter.crc32(Data("123456789".utf8)) == 0xCBF4_3926)
    }
}
