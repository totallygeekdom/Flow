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
        data.updateProgress(videoId: "a", progress: 0.01, position: 5)
        XCTAssertNil(data.resumePosition(videoId: "a", duration: 600), "under 10 seconds starts over")
        data.updateProgress(videoId: "a", progress: 0.5, position: 300)
        XCTAssertEqual(data.resumePosition(videoId: "a", duration: 600), 300)
        data.recordWatch(video)
        XCTAssertEqual(data.resumePosition(videoId: "a", duration: 600), 300, "kept when rewatched")
        data.updateProgress(videoId: "a", progress: 1, position: 595)
        XCTAssertNil(data.resumePosition(videoId: "a", duration: 600), "finished videos start over")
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
