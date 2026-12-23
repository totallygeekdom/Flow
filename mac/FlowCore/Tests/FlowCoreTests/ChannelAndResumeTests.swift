import XCTest
@testable import FlowCore

final class ChannelAndResumeTests: XCTestCase {
    func testChannelVideosTabParsesHeaderAndVideos() throws {
        let json = try JSON(data: Data(#"""
        {"metadata":{"channelMetadataRenderer":{"title":"Mumbo Jumbo",
           "avatar":{"thumbnails":[{"url":"https://yt3.ggpht.com/a.jpg","width":900}]}}},
         "header":{"pageHeaderRenderer":{"content":{"pageHeaderViewModel":{
           "metadata":{"contentMetadataViewModel":{"metadataRows":[
             {"metadataParts":[{"text":{"content":"@ThatMumboJumbo"}}]},
             {"metadataParts":[{"text":{"content":"9.79M subscribers"}},{"text":{"content":"1.1K videos"}}]}]}}}}}},
         "contents":{"twoColumnBrowseResultsRenderer":{"tabs":[{"tabRenderer":{"content":{"richGridRenderer":{"contents":[
           {"richItemRenderer":{"content":{"videoRenderer":{"videoId":"v1","title":{"runs":[{"text":"Hermitcraft 11: Episode 20"}]},
             "lengthText":{"simpleText":"25:01"},"viewCountText":{"simpleText":"812,345 views"},
             "publishedTimeText":{"simpleText":"3 days ago"}}}}}
         ]}}}}]}}}
        """#.utf8))
        let page = ChannelPageParser.parse(json, channelId: "UCX", tab: .videos)
        XCTAssertEqual(page.channel.name, "Mumbo Jumbo")
        XCTAssertEqual(page.channel.subscriberText, "9.79M subscribers")
        XCTAssertEqual(page.channel.thumbnailURL?.absoluteString, "https://yt3.ggpht.com/a.jpg")
        XCTAssertEqual(page.videos.map(\.id), ["v1"])
        XCTAssertEqual(page.videos.first?.channelName, "Mumbo Jumbo", "filled in from the header")
        XCTAssertEqual(page.videos.first?.channelId, "UCX")
        XCTAssertEqual(page.videos.first?.publishedText, "3 days ago")
    }

    func testResumePositionSkipsBarelyStartedAndFinishedVideos() {
        var data = LibraryData()
        let video = Video(id: "a", title: "A", channelName: "C", duration: 600)
        data.recordWatch(video)
        XCTAssertNil(data.resumePosition(videoId: "a", duration: 600))
        data.updateProgress(videoId: "a", progress: 0.001, position: 0.4)
        XCTAssertNil(data.resumePosition(videoId: "a", duration: 600), "nothing to go back to")
        data.updateProgress(videoId: "a", progress: 0.5, position: 300)
        XCTAssertEqual(data.resumePosition(videoId: "a", duration: 600), 300)
        data.recordWatch(video)
        XCTAssertEqual(data.resumePosition(videoId: "a", duration: 600), 300, "kept when rewatched")
        data.updateProgress(videoId: "a", progress: 1, position: 595)
        XCTAssertNil(data.resumePosition(videoId: "a", duration: 600), "finished videos start over")
    }

    func testVideoSignalsFollowAndroid() {
        XCTAssertNil(WatchRules.videoSignal(furthest: 5, duration: 600), "a bounce says nothing")
        XCTAssertEqual(WatchRules.videoSignal(furthest: 30, duration: 600), .skipped(0.05))
        XCTAssertEqual(WatchRules.videoSignal(furthest: 120, duration: 600), .watched(0.2))
        XCTAssertEqual(WatchRules.videoSignal(furthest: 5, duration: 20), .watched(0.25))
        XCTAssertNil(WatchRules.videoSignal(furthest: 100, duration: 0))
    }

    func testShortSignalsFollowAndroid() {
        XCTAssertEqual(WatchRules.shortSignal(furthest: 30, duration: 30), .watched(1))
        XCTAssertEqual(WatchRules.shortSignal(furthest: 21, duration: 30), .watched(0.7))
        XCTAssertNil(WatchRules.shortSignal(furthest: 12, duration: 30), "the middle is neutral")
        XCTAssertEqual(WatchRules.shortSignal(furthest: 3, duration: 30), .skipped(0.1))
        XCTAssertNil(WatchRules.shortSignal(furthest: 20, duration: 100), "past 15 seconds isn't a rejection")
    }

    func testWatchedMeansAlmostFinished() {
        XCTAssertTrue(WatchRules.isWatched(fraction: 0.95, duration: 600))
        XCTAssertFalse(WatchRules.isWatched(fraction: 0.89, duration: 600))
        XCTAssertFalse(WatchRules.isWatched(fraction: 0.95, duration: 3600), "three minutes left")
        XCTAssertTrue(WatchRules.isWatched(fraction: 0.95, duration: nil))
    }

    func testUnreadableLibraryFileIsKept() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = JSONFileStore<LibraryData>(filename: "library.json", directory: directory)
        try Data("not json".utf8).write(to: store.url)
        XCTAssertNil(store.load())
        try store.save(LibraryData())
        let kept = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .first { $0.hasPrefix("library.json.unreadable-") }
        XCTAssertNotNil(kept)
    }

    func testOldLibraryFilesWithoutNewFieldsStillLoad() throws {
        let json = #"{"subscriptions":[],"history":[{"video":{"id":"a","title":"A","channelName":"C"},"watchedAt":"2026-12-14T10:00:00Z","progress":0.5}]}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try decoder.decode(LibraryData.self, from: Data(json.utf8))
        XCTAssertEqual(data.history.first?.video.isShort, false)
        XCTAssertNil(data.history.first?.position)
    }
}
