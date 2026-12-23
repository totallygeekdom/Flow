import XCTest
@testable import FlowCore

final class LibraryAndFeedTests: XCTestCase {
    func testHistoryMovesRewatchedVideoToTopAndKeepsProgress() {
        var data = LibraryData()
        let a = Video(id: "a", title: "A", channelName: "C")
        let b = Video(id: "b", title: "B", channelName: "C")
        data.recordWatch(a)
        data.updateProgress(videoId: "a", progress: 0.6)
        data.recordWatch(b)
        data.recordWatch(a)
        XCTAssertEqual(data.history.map(\.id), ["a", "b"])
        XCTAssertEqual(data.history[0].progress, 0.6)
        data.updateProgress(videoId: "a", progress: 0.2)
        XCTAssertEqual(data.history[0].progress, 0.6, "progress only moves forward")
    }

    func testJSONFileStoreRoundTrips() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = JSONFileStore<LibraryData>(filename: "library.json", directory: directory)
        XCTAssertNil(store.load())
        var data = LibraryData()
        data.subscriptions = [Channel(id: "UC1", name: "One")]
        data.recordWatch(Video(id: "v", title: "V", channelName: "One", publishedAt: Date(timeIntervalSince1970: 1_700_000_000)))
        try store.save(data)
        // ISO 8601 keeps whole seconds, so compare dates to the second.
        let loaded = try XCTUnwrap(store.load())
        XCTAssertEqual(loaded.subscriptions, data.subscriptions)
        XCTAssertEqual(loaded.history.map(\.video), data.history.map(\.video))
        XCTAssertEqual(loaded.history.map(\.progress), data.history.map(\.progress))
        XCTAssertEqual(loaded.history[0].watchedAt.timeIntervalSince1970,
                       data.history[0].watchedAt.timeIntervalSince1970, accuracy: 1)
    }
}
