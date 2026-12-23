import XCTest
@testable import FlowCore

/// Imports a small invented backup, shaped like the ones Flow on Android exports.
final class BackupImportTests: XCTestCase {
    private func backup() throws -> AndroidBackup {
        try AndroidBackup(zip: XCTUnwrap(Data(base64Encoded: Self.zip, options: .ignoreUnknownCharacters)))
    }

    private let libraryParts = Set(BackupPart.allCases.filter(\.isInLibrary))

    func testReadsTheZip() throws {
        let backup = try backup()
        XCTAssertEqual(backup.brainJSON, "{\"schemaVersion\":21}")
        XCTAssertEqual(backup.appData.subscriptions?.count, 2)
    }

    func testRejectsOtherFiles() throws {
        XCTAssertThrowsError(try AndroidBackup(zip: Data("not a zip at all, just some text".utf8))) {
            XCTAssertEqual($0 as? AndroidBackup.BackupError, .notAFlowBackup)
        }
        // A real zip with nothing in it.
        let empty = Data([0x50, 0x4b, 0x05, 0x06] + [UInt8](repeating: 0, count: 18))
        XCTAssertThrowsError(try AndroidBackup(zip: empty)) {
            XCTAssertEqual($0 as? AndroidBackup.BackupError, .notAFlowBackup)
        }
        // Cut short, and with bytes changed in the middle: an error, never a crash.
        let whole = try XCTUnwrap(Data(base64Encoded: Self.zip, options: .ignoreUnknownCharacters))
        XCTAssertThrowsError(try AndroidBackup(zip: whole.dropLast(40)))
        XCTAssertThrowsError(try AndroidBackup(zip: whole.dropFirst(200)))
    }

    func testOpensAZipWhateverItsName() throws {
        let file = try temporaryDirectory().appendingPathComponent("backup.download")
        try XCTUnwrap(Data(base64Encoded: Self.zip, options: .ignoreUnknownCharacters)).write(to: file)
        XCTAssertEqual(try AndroidBackup(contentsOf: file).appData.subscriptions?.count, 2)
    }

    func testOpensAnUnpackedFolderAlsoOneLevelDown() throws {
        let top = try temporaryDirectory()
        XCTAssertThrowsError(try AndroidBackup(contentsOf: top)) {
            XCTAssertEqual($0 as? AndroidBackup.BackupError, .notAFlowBackup)
        }
        let inner = top.appendingPathComponent("flow_master_backup")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try XCTUnwrap(backup().rawAppData).write(to: inner.appendingPathComponent("app_data.json"))
        XCTAssertEqual(try AndroidBackup(contentsOf: inner).appData.subscriptions?.count, 2)
        XCTAssertNil(try AndroidBackup(contentsOf: inner).brainJSON)
        XCTAssertEqual(try AndroidBackup(contentsOf: top).appData.subscriptions?.count, 2)

        try FileManager.default.copyItem(at: inner, to: top.appendingPathComponent("another"))
        XCTAssertThrowsError(try AndroidBackup(contentsOf: top)) {
            XCTAssertEqual($0 as? AndroidBackup.BackupError, .severalBackups)
        }
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    func testTranslatesTheLibrary() throws {
        let imported = BackupLibrary(try backup())
        let library = imported.library
        XCTAssertEqual(library.subscriptions.map(\.name), ["Art Desk", "Zoo Cam"])
        XCTAssertEqual(library.shortsHiddenChannels.map(\.name), ["Zoo Cam"])

        XCTAssertEqual(library.history.map(\.id), ["vidB", "vidA"], "newest first, no music or phone files")
        XCTAssertTrue(library.history[0].video.isShort)
        XCTAssertEqual(library.history[0].progress, 0)
        XCTAssertNil(library.history[0].video.duration)
        XCTAssertEqual(library.history[1].progress, 0.25)
        XCTAssertEqual(library.history[1].position, 30, "milliseconds become seconds")
        XCTAssertEqual(library.history[1].watchedAt, Date(timeIntervalSince1970: 1_700_000_000))

        XCTAssertEqual(library.liked.map(\.id), ["new", "old"])
        XCTAssertEqual(library.watchLater.map(\.id), ["v1", "v2"], "in Android's order")
        XCTAssertEqual(library.watchLater[1].duration, 120)
        XCTAssertEqual(library.savedShortsPlaylist?.videos.map(\.id), ["v3"])
        XCTAssertEqual(library.savedShortsPlaylist?.videos.first?.isShort, true)
        XCTAssertEqual(library.userPlaylists.first?.name, "Crafts")
        XCTAssertEqual(library.savedPlaylists.map(\.id), ["PLyt"])
        XCTAssertEqual(library.blockedChannels.map(\.name), ["Pot Co", "UCunknown"], "names found elsewhere in the backup")
        XCTAssertEqual(imported.skipped, [
            "1 music item", "1 video file on the phone", "1 playlist entry without video details", "1 past search",
        ])
    }

    func testAddingKeepsWhatIsHereAndRunsTwiceSafely() throws {
        let imported = BackupLibrary(try backup())
        var here = LibraryData()
        here.subscriptions = [Channel(id: "UCmine", name: "Mine"), Channel(id: "UCzoo", name: "Zoo Cam")]
        here.toggleSavedShort(Video(id: "s0", title: "Mine", channelName: ""))
        here.dislikedVideoIds = ["old"]
        here.recordWatch(Video(id: "vidA", title: "Knots", channelName: ""), at: Date(timeIntervalSince1970: 1_800_000_000))
        here.updateProgress(videoId: "vidA", progress: 0.1, position: 12)

        let first = imported.merged(into: here, parts: libraryParts, mode: .add)
        XCTAssertEqual(first.library.subscriptions.map(\.id), ["UCart", "UCmine", "UCzoo"])
        XCTAssertEqual(first.added[.subscriptions], 1)
        XCTAssertEqual(first.library.history.map(\.id), ["vidA", "vidB"])
        XCTAssertEqual(first.library.history[0].position, 12, "the later watch, here, wins")
        XCTAssertEqual(first.library.history[0].progress, 0.25, "furthest progress is kept")
        XCTAssertEqual(first.library.liked.map(\.id), ["new"], "disliked here stays disliked")
        XCTAssertEqual(first.library.savedShortsPlaylist?.videos.map(\.id), ["s0", "v3"])
        XCTAssertEqual(first.library.userPlaylists.filter { $0.name == LibraryData.savedShortsName }.count, 1)

        let second = imported.merged(into: first.library, parts: libraryParts, mode: .add)
        XCTAssertEqual(second.library, first.library)
        XCTAssertEqual(second.added.values.reduce(0, +), 0)
    }

    func testReplacingTouchesOnlyTheChosenParts() throws {
        var here = LibraryData()
        here.subscriptions = [Channel(id: "UCmine", name: "Mine")]
        here.watchLater = [Video(id: "w", title: "W", channelName: "")]
        let result = BackupLibrary(try backup()).merged(into: here, parts: [.subscriptions], mode: .replace).library
        XCTAssertEqual(result.subscriptions.map(\.id), ["UCart", "UCzoo"])
        XCTAssertEqual(result.watchLater, here.watchLater)
        XCTAssertTrue(result.history.isEmpty)
    }

    func testReplacingWithNothingKeepsWhatIsHere() {
        var here = LibraryData()
        here.liked = [Video(id: "l", title: "L", channelName: "")]
        let empty = BackupLibrary(AndroidBackup(appData: .init()))
        XCTAssertEqual(empty.merged(into: here, parts: libraryParts, mode: .replace).library, here)
    }

    func testSnapshotPutsBackOnlyTheImportedParts() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        XCTAssertNil(ImportSnapshot.latest(in: directory))
        var before = LibraryData()
        before.subscriptions = [Channel(id: "UCmine", name: "Mine")]
        try ImportSnapshot.save(
            in: directory, parts: [.settings, .subscriptions], library: before, brainJSON: "{}",
            settings: ["skipSeconds": 10, "autoplay": true], appData: Data("raw".utf8)
        )

        var now = BackupLibrary(try backup()).merged(into: before, parts: libraryParts, mode: .replace).library
        let snapshot = try XCTUnwrap(ImportSnapshot.latest(in: directory))
        XCTAssertEqual(snapshot.info.parts, [.subscriptions, .settings])
        XCTAssertEqual(snapshot.brainJSON, "{}")
        XCTAssertEqual(snapshot.settings?["skipSeconds"] as? Int, 10)
        XCTAssertEqual(snapshot.settings?["autoplay"] as? Bool, true)
        now.restore(snapshot.info.parts, from: try XCTUnwrap(snapshot.library))
        XCTAssertEqual(now.subscriptions, before.subscriptions)
        XCTAssertEqual(now.history.count, 2, "history wasn't part of that import")
        snapshot.delete()
        XCTAssertNil(ImportSnapshot.latest(in: directory))
    }

    func testOnlyTheNewestSnapshotsAreKept() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        for minute in 1...7 {
            try ImportSnapshot.save(
                in: directory, parts: [.liked], library: LibraryData(), brainJSON: nil, settings: nil, appData: nil,
                date: Date(timeIntervalSince1970: 1_700_000_000 + Double(minute) * 60)
            )
        }
        let kept = ImportSnapshot.all(in: directory).map(\.info.date.timeIntervalSince1970)
        XCTAssertEqual(kept, [7, 6, 5, 4, 3].map { 1_700_000_000 + $0 * 60 })
    }

    func testSettings() throws {
        let values = BackupSettings.values(from: try backup().appData.settings)
        XCTAssertEqual(values, [
            "sponsorBlockEnabled": .bool(false), "autoplay": .bool(false),
            "skipSeconds": .int(15), "doubleTapSeekSeconds": .int(20), "preferredQuality": .string("1440p"),
            "preferredSubtitleLanguage": .string("fr"),
        ], "only settings in the backup; captions stay off unless Android turns them on by itself")
        let auto = AndroidBackup.Settings(strings: ["default_quality_wifi": "Auto", "preferred_subtitle_language": "fr"], booleans: ["auto_enable_subtitles": true])
        XCTAssertEqual(BackupSettings.values(from: auto), [
            "captionLanguage": .string("fr"), "preferredSubtitleLanguage": .string("fr"), "autoEnableSubtitles": .bool(true),
        ])
        let mini = AndroidBackup.Settings(booleans: ["mini_player_show_skip_controls": true], floats: ["mini_player_scale": 0.5500001])
        XCTAssertEqual(BackupSettings.values(from: mini), ["miniPlayerShowSkipControls": .bool(true), "miniPlayerScale": .double(0.55)])
    }

    func testConvertsSettingsStoredDifferently() {
        let android = AndroidBackup.Settings(
            strings: ["shorts_quality_wifi": "480p", "subtitle_edge_type": "OUTLINE", "double_tap_seek_zone": "EDGE_TO_EDGE"],
            booleans: ["hide_watched_videos": true],
            ints: ["subtitle_text_color": -256, "shorts_auto_scroll_seconds": 90],
            floats: ["shorts_playback_speed": 1.6],
            stringSets: ["hidden_watch_actions": ["SHARE", "SAVE"]]
        )
        XCTAssertEqual(BackupSettings.values(from: android), [
            "shortsMaxHeight": .int(480), "subtitleEdgeType": .string("OUTLINE"), "hideWatchedVideosFromHome": .bool(true),
            "subtitleTextColor": .int(0xFFFF_FF00), "shortsAutoScrollSeconds": .int(20), "shortsPlaybackSpeed": .double(1.5),
            "hiddenWatchActions": .string("SAVE,SHARE"),
        ])
    }

    func testSponsorBlockCategories() {
        let android = AndroidBackup.Settings(
            strings: ["sb_action_intro": "SHOW_TOAST", "sb_action_outro": "SOMETHING_NEW"], ints: ["sb_color_filler": -16_711_936]
        )
        XCTAssertEqual(BackupSettings.values(from: android), ["sbAction_intro": .string("SHOW_TOAST"), "sbColor_filler": .int(0x00FF00)])
    }

    func testChannelSpeeds() {
        let android = AndroidBackup.Settings(stringSets: ["channel_playback_speeds": ["UCart|1.5", "UCzoo|2.0", "broken"]])
        XCTAssertEqual(BackupSettings.values(from: android), ["channelPlaybackSpeeds": .speeds(["UCart": 1.5, "UCzoo": 2])])
    }

    /// Made with a script from invented data.
    private static let zip = """
    UEsDBBQAAAAIAElOl13y7E07UwMAAMQKAAANAAAAYXBwX2RhdGEuanNvbsVW23LTMBD9FY+eQ5s4LZe8lQBDoUBnknKdjkex14moIhldmqad/Dsr2Y7lmBLK
    S/PQsVbS2XN2V7u9I9egNJOCjOIeuWawesu0kWpNRj/ucJ2BPM3IyH2dkB4xzHDA5XshjY5yqaIZzJkQiIG76YLiJ/cXLsZX7kxj/UiX9c1ospCFQ1vY5UxQ
    xi8Ux62FMYUeHR7CDV0WHA5SuTykBz+LOR4tpGbG0xz28dcjmVW0NAzi0mLYErTBq2h61m9+PcL0B6tZSkY55RrcGgkoE6zPZEp5td70doS/DITvqOzI66pq
    kT/e4f5H2oN9tI2ye1hrKeYB65OoMjRMBiGNuEVjGLh2rtrQOUPIBvp8IQVEKWfFg+Ar6h7+skc0UJUuwtJjztcAMX9ZcCZSl1MYL1ytC8di+vrrlHggO9Op
    YoVzrD1Quyhvpezk7LuU0ZguG/u0zuA9RXnri9KFpQ1OMTm74CfKRK9AX/0Z3XMuOF1zlK4b4ZpeQ5Zol26nWZRYE2eNJrWV6QsNaqyAGsjqqkjL5QmWycAx
    9HAratJFwnFDNWhfnDE6q4z7wOItWDFoMMaK5vdz2S3gkFv4QrfQ52dr04C/UXIZfZN2amfQdVFh+sIcSyscaNzycRwG97M7V0a4Np12QxO8+3i3nmmWlbgv
    HN9/Axm0QPp/BdnJeYAybKN0bvqM3O913/k5vuC2WBe46yZgbItav3ofzWjQqfZzbO7j4IVVD6NoTYLp/rZfVG2/20ubrvK0Xw6sOvmuZdqCS5q9wkTg6XdU
    RHEvivvxEdmWmM9rW0b8qDJwfP2XjmFHx/BxdTx/kA6sMM6uIAveZVORkmeBuk88AxW50/cLrHlMIJUi08595WDbCRt4AasA/iOsHg4fosdODNoNCHOuIAcF
    IgU8dEdmXKZ4alyiOplN+C/GVuBQWwlyuXET0Bgm5uUtKTlQ4b91gYNMqsQjJSDojAfdj1oj3dPe2UA8Joy/n0mLG4mhRaIBrvBPpcCV3Q0ZPcHYkByzVB7P
    MVgHx2jisiLDO82aaKNqqhnk1HKT/LKUM7NOVixnbnAfHfX9PwQ+HMr1NTvzAccuKeaWzl14c0W2aBMoCYQDvGqGCdyk3GLfTNJWHN0sv9xsNr8BUEsDBBQA
    AAAAAElOl114og/SFAAAABQAAAARAAAAZW5naW5lX2JyYWluLmpzb257InNjaGVtYVZlcnNpb24iOjIxfVBLAQIUAxQAAAAIAElOl13y7E07UwMAAMQKAAAN
    AAAAAAAAAAAAAACAAQAAAABhcHBfZGF0YS5qc29uUEsBAhQDFAAAAAAASU6XXXiiD9IUAAAAFAAAABEAAAAAAAAAAAAAAIABfgMAAGVuZ2luZV9icmFpbi5q
    c29uUEsFBgAAAAACAAIAegAAAMEDAAAAAA==
    """
}
