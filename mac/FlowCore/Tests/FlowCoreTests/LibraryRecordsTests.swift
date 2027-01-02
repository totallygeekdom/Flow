import XCTest
@testable import FlowCore

/// Made-up libraries written as Android's records and read back.
final class LibraryRecordsTests: XCTestCase {
    private func video(_ id: String) -> Video { Video(id: id, title: "Video \(id)", channelName: "Someone", duration: 100) }

    private func library() -> LibraryData {
        var data = LibraryData()
        data.recordWatch(video("h1"), at: Date(timeIntervalSince1970: 1000))
        data.updateProgress(videoId: "h1", progress: 0.5, position: 50)
        data.toggleLike(video("l1"))
        data.toggleWatchLater(video("w1"))
        let mix = data.createPlaylist(named: "Mix")
        data.togglePlaylistMembership(video("p1"), in: mix)
        data.toggleSavedShort(video("s1"))
        data.subscriptions = [Channel(id: "UCa", name: "A")]
        data.subscribedDates["UCa"] = Date(timeIntervalSince1970: 5)
        return data
    }

    func testWritingItsOwnRecordsBackChangesNothing() {
        let before = library()
        var after = before
        LibraryRecords.apply(LibraryRecords.records(from: before), to: &after)
        XCTAssertEqual(after.history, before.history)
        XCTAssertEqual(after.liked, before.liked)
        XCTAssertEqual(after.watchLater, before.watchLater)
        XCTAssertEqual(after.userPlaylists, before.userPlaylists)
        XCTAssertEqual(after.subscriptions, before.subscriptions)
    }

    func testAnEmptyMacTakesEverything() {
        var mac = LibraryData()
        LibraryRecords.apply(LibraryRecords.records(from: library()), to: &mac)
        XCTAssertEqual(mac.history.map(\.id), ["h1"])
        XCTAssertEqual(mac.history.first?.position, 50)
        XCTAssertEqual(mac.liked.map(\.id), ["l1"])
        XCTAssertEqual(mac.watchLater.map(\.id), ["w1"])
        XCTAssertEqual(mac.userPlaylists.first { $0.name == "Mix" }?.videos.map(\.id), ["p1"])
        XCTAssertTrue(mac.isSavedShort("s1"))
        XCTAssertEqual(mac.subscribedDates["UCa"], Date(timeIntervalSince1970: 5))
    }

    func testOnlyRecordsMarkedDeletedRemoveAnything() {
        var mac = library()
        let mix = mac.userPlaylists.first { $0.name == "Mix" }!.id
        LibraryRecords.apply([:], to: &mac)
        XCTAssertEqual(mac.history.count, 1)
        LibraryRecords.apply(
            [
                "watch_history": [#"{"videoId":"h1","deleted":true}"#],
                "likes": [#"{"kind":"video","id":"l1","state":"none"}"#],
                "subscribed_channels": [#"{"channelId":"UCa","deleted":true}"#],
                "playlists": [
                    #"{"syncId":"\#(mix)","title":"Mix","items":[{"videoId":"p1","deleted":true}]}"#,
                    #"{"syncId":"reserved:watch-later","deleted":false,"items":[{"videoId":"w2","title":"New"}]}"#,
                ],
            ], to: &mac)
        XCTAssertTrue(mac.history.isEmpty)
        XCTAssertTrue(mac.liked.isEmpty)
        XCTAssertTrue(mac.subscriptions.isEmpty)
        XCTAssertEqual(mac.userPlaylists.first { $0.id == mix }?.videos, [])
        XCTAssertEqual(mac.watchLater.map(\.id), ["w1", "w2"])
    }

    func testHistoryKeepsTheLaterTimeAndFurthestPosition() {
        var mac = library()
        LibraryRecords.apply(
            ["watch_history": [#"{"videoId":"h1","watchedAtMs":2000000,"progress":0.2,"durationSeconds":100}"#]], to: &mac)
        XCTAssertEqual(mac.history.first?.watchedAt, Date(timeIntervalSince1970: 2000))
        XCTAssertEqual(mac.history.first?.progress, 0.5)
        XCTAssertEqual(mac.history.first?.position, 50)
    }

    func testDatesSurviveSavingTheLibrary() throws {
        let data = library()
        let reread = try JSONDecoder().decode(LibraryData.self, from: JSONEncoder().encode(data))
        XCTAssertEqual(reread.subscribedDates, data.subscribedDates)
        XCTAssertEqual(reread.addedDates.keys.sorted(), data.addedDates.keys.sorted())
        XCTAssertEqual(reread.likedDates.keys.sorted(), ["l1"])
    }

    func testFilesOnThisMacAreNeitherSentNorRemoved() {
        var mac = LibraryData()
        mac.recordWatch(video("local_1"), at: Date(timeIntervalSince1970: 10))
        mac.toggleLike(video("local_2"))
        mac.toggleWatchLater(video("local_3"))
        let records = LibraryRecords.records(from: mac)
        XCTAssertFalse(records.values.joined().contains { $0.contains("local_") })
        LibraryRecords.apply(records, to: &mac)
        XCTAssertEqual(mac.history.map(\.id), ["local_1"])
        XCTAssertEqual(mac.liked.map(\.id), ["local_2"])
        XCTAssertEqual(mac.watchLater.map(\.id), ["local_3"])
    }
}
