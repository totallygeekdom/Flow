import XCTest
@testable import FlowCore

final class LibraryAndFeedTests: XCTestCase {
    func testChannelFeedParsesEntries() {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns:media="http://search.yahoo.com/mrss/" xmlns="http://www.w3.org/2005/Atom">
         <title>Blender</title>
         <author><name>Blender</name></author>
         <entry>
          <yt:videoId>aqz-KE-bpKQ</yt:videoId>
          <yt:channelId>UCSMOQeBJ2RAnuFungnQOxLg</yt:channelId>
          <title>Big Buck Bunny 60fps 4K</title>
          <author><name>Blender</name></author>
          <published>2014-11-10T14:05:57+00:00</published>
          <media:group>
           <media:title>Big Buck Bunny 60fps 4K</media:title>
           <media:thumbnail url="https://i.ytimg.com/vi/aqz-KE-bpKQ/hqdefault.jpg" width="480" height="360"/>
           <media:community><media:statistics views="23456789"/></media:community>
          </media:group>
         </entry>
        </feed>
        """
        let feed = ChannelFeedParser.parse(Data(xml.utf8), channelId: "UCSMOQeBJ2RAnuFungnQOxLg")
        XCTAssertEqual(feed.name, "Blender")
        XCTAssertEqual(feed.videos.count, 1)
        let video = feed.videos[0]
        XCTAssertEqual(video.id, "aqz-KE-bpKQ")
        XCTAssertEqual(video.title, "Big Buck Bunny 60fps 4K")
        XCTAssertEqual(video.channelName, "Blender")
        XCTAssertEqual(video.channelId, "UCSMOQeBJ2RAnuFungnQOxLg")
        XCTAssertEqual(video.viewCount, 23_456_789)
        XCTAssertNotNil(video.publishedAt)
        XCTAssertEqual(video.thumbnailURL?.absoluteString, "https://i.ytimg.com/vi/aqz-KE-bpKQ/hqdefault.jpg")
    }

    func testRelatedParsesLockups() throws {
        let json = try JSON(data: Data(#"""
        {"contents":{"twoColumnWatchNextResults":{"secondaryResults":{"secondaryResults":{"results":[
          {"lockupViewModel":{"contentId":"abc123","contentType":"LOCKUP_CONTENT_TYPE_VIDEO",
            "contentImage":{"thumbnailViewModel":{"image":{"sources":[{"url":"https://i.ytimg.com/s.jpg","width":168},{"url":"https://i.ytimg.com/l.jpg","width":336}]},
              "overlays":[{"thumbnailOverlayBadgeViewModel":{"thumbnailBadges":[{"thumbnailBadgeViewModel":{"text":"12:34"}}]}}]}},
            "metadata":{"lockupMetadataViewModel":{"title":{"content":"Sintel"},
              "metadata":{"contentMetadataViewModel":{"metadataRows":[
                {"metadataParts":[{"text":{"content":"Blender"}}]},
                {"metadataParts":[{"text":{"content":"1,234 views"}},{"text":{"content":"2 years ago"}}]}]}}}}}},
          {"lockupViewModel":{"contentId":"PL1","contentType":"LOCKUP_CONTENT_TYPE_PLAYLIST"}}
        ]}}}}}
        """#.utf8))
        let videos = RelatedParser.videos(from: json)
        XCTAssertEqual(videos.map(\.id), ["abc123"])
        XCTAssertEqual(videos[0].title, "Sintel")
        XCTAssertEqual(videos[0].channelName, "Blender")
        XCTAssertEqual(videos[0].duration, 754)
        XCTAssertEqual(videos[0].viewCount, 1234)
        XCTAssertEqual(videos[0].thumbnailURL?.absoluteString, "https://i.ytimg.com/l.jpg")
    }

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
