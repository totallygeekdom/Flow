import XCTest
@testable import FlowCore

final class InnerTubeParsingTests: XCTestCase {
    private func json(_ string: String) throws -> JSON {
        try JSON(data: Data(string.utf8))
    }

    func testSearchFindsNestedVideoRenderers() throws {
        let response = try json("""
        {"contents":{"twoColumnSearchResultsRenderer":{"primaryContents":{"sectionListRenderer":{"contents":[
          {"itemSectionRenderer":{"contents":[
            {"videoRenderer":{
              "videoId":"jNQXAC9IVRw",
              "title":{"runs":[{"text":"Me at the zoo"}]},
              "ownerText":{"runs":[{"text":"jawed","navigationEndpoint":{"browseEndpoint":{"browseId":"UC4QobU6STFB0P71PMvOGN5A"}}}]},
              "lengthText":{"simpleText":"0:19"},
              "viewCountText":{"simpleText":"371,234,567 views"},
              "thumbnail":{"thumbnails":[{"url":"https://i.ytimg.com/a.jpg","width":360},{"url":"https://i.ytimg.com/b.jpg","width":720}]}
            }},
            {"adSlotRenderer":{}}
          ]}}
        ]}}}}}
        """)
        let videos = SearchParser.videos(from: response)
        XCTAssertEqual(videos.count, 1)
        let video = try XCTUnwrap(videos.first)
        XCTAssertEqual(video.id, "jNQXAC9IVRw")
        XCTAssertEqual(video.title, "Me at the zoo")
        XCTAssertEqual(video.channelName, "jawed")
        XCTAssertEqual(video.channelId, "UC4QobU6STFB0P71PMvOGN5A")
        XCTAssertEqual(video.duration, 19)
        XCTAssertEqual(video.viewCount, 371_234_567)
        XCTAssertEqual(video.thumbnailURL?.absoluteString, "https://i.ytimg.com/b.jpg")
    }

    func testParseDuration() {
        XCTAssertEqual(SearchParser.parseDuration("4:05"), 245)
        XCTAssertEqual(SearchParser.parseDuration("1:02:03"), 3723)
        XCTAssertNil(SearchParser.parseDuration("LIVE"))
    }

    func testUnplayableVideoThrowsReason() throws {
        let response = try json(#"{"playabilityStatus":{"status":"LOGIN_REQUIRED","reason":"Sign in to confirm your age"}}"#)
        XCTAssertThrowsError(try PlayerParser.info(from: response)) { error in
            XCTAssertEqual(error as? InnerTubeError, .unplayable(reason: "Sign in to confirm your age"))
        }
    }

    private let playerResponse = #"""
    {"playabilityStatus":{"status":"OK"},
     "videoDetails":{"videoId":"abc","title":"T","author":"A","channelId":"UC1","lengthSeconds":"300","viewCount":"42","shortDescription":"D"},
     "streamingData":{
       "formats":[{"itag":18,"url":"https://v.example/18","mimeType":"video/mp4; codecs=\"avc1.42001E, mp4a.40.2\"","bitrate":500000,"width":640,"height":360}],
       "adaptiveFormats":[
         {"itag":137,"url":"https://v.example/137","mimeType":"video/mp4; codecs=\"avc1.640028\"","bitrate":4000000,"width":1920,"height":1080},
         {"itag":136,"url":"https://v.example/136","mimeType":"video/mp4; codecs=\"avc1.4d401f\"","bitrate":2000000,"width":1280,"height":720},
         {"itag":313,"url":"https://v.example/313","mimeType":"video/webm; codecs=\"vp9\"","bitrate":9000000,"width":3840,"height":2160},
         {"itag":140,"url":"https://v.example/140","mimeType":"audio/mp4; codecs=\"mp4a.40.2\"","bitrate":130000,"audioTrack":{"audioIsDefault":true}},
         {"itag":141,"url":"https://v.example/141","mimeType":"audio/mp4; codecs=\"mp4a.40.2\"","bitrate":250000,"audioTrack":{"audioIsDefault":false}},
         {"itag":251,"signatureCipher":"s=...","mimeType":"audio/webm; codecs=\"opus\"","bitrate":160000}
       ]}}
    """#

    func testPlayerParsesDetailsAndSkipsCipheredFormats() throws {
        let info = try PlayerParser.info(from: try json(playerResponse))
        XCTAssertEqual(info.video.title, "T")
        XCTAssertEqual(info.video.duration, 300)
        XCTAssertEqual(info.description, "D")
        XCTAssertEqual(info.adaptiveFormats.count, 5)
        XCTAssertEqual(info.muxedFormats.count, 1)
    }

    func testBestSourcePicksH264AtPreferredHeightAndDefaultAudio() throws {
        let info = try PlayerParser.info(from: try json(playerResponse))
        guard case .separate(let video, let audio) = info.bestSource(maxHeight: 720) else {
            return XCTFail("expected separate streams")
        }
        XCTAssertEqual(video.itag, 136)
        XCTAssertEqual(audio.itag, 140)

        guard case .separate(let full, _) = info.bestSource(maxHeight: 1080) else {
            return XCTFail("expected separate streams")
        }
        XCTAssertEqual(full.itag, 137)
    }

    func testBestSourcePrefersHLS() throws {
        var info = try PlayerParser.info(from: try json(playerResponse))
        info.hlsManifestURL = URL(string: "https://manifest.example/hls.m3u8")
        XCTAssertEqual(info.bestSource(), .hls(URL(string: "https://manifest.example/hls.m3u8")!))
    }

    func testParseViewCount() {
        XCTAssertEqual(SearchParser.parseViewCount("1,234,567 views"), 1_234_567)
        XCTAssertEqual(SearchParser.parseViewCount("22M views"), 22_000_000)
        XCTAssertEqual(SearchParser.parseViewCount("1.2M views"), 1_200_000)
        XCTAssertEqual(SearchParser.parseViewCount("850K views"), 850_000)
        XCTAssertEqual(SearchParser.parseViewCount("3 views"), 3)
        XCTAssertEqual(SearchParser.parseViewCount("6.6K"), 6_600)
        XCTAssertEqual(SearchParser.parseViewCount("8.6M"), 8_600_000)
        XCTAssertNil(SearchParser.parseViewCount("1h ago"))
        XCTAssertNil(SearchParser.parseViewCount("2 years ago"))
        XCTAssertNil(SearchParser.parseViewCount("No views"))
    }
}

final class SearchKindsTests: XCTestCase {
    func testSearchResultsIncludeChannelsPlaylistsAndShorts() throws {
        let json = try JSON(data: Data(#"""
        {"contents":[
          {"channelRenderer":{"channelId":"UCX","title":{"simpleText":"Mumbo Jumbo"},
            "thumbnail":{"thumbnails":[{"url":"//yt3.ggpht.com/a.jpg","width":88},{"url":"//yt3.ggpht.com/b.jpg","width":176}]},
            "subscriberCountText":{"simpleText":"@ThatMumboJumbo"},"videoCountText":{"simpleText":"9.8M subscribers"}}},
          {"lockupViewModel":{"contentId":"PL123","contentType":"LOCKUP_CONTENT_TYPE_PLAYLIST",
            "contentImage":{"collectionThumbnailViewModel":{"primaryThumbnail":{"thumbnailViewModel":{
              "image":{"sources":[{"url":"https://i.ytimg.com/p.jpg","width":480}]},
              "overlays":[{"thumbnailOverlayBadgeViewModel":{"thumbnailBadges":[{"thumbnailBadgeViewModel":{"text":"42 videos"}}]}}]}}}},
            "metadata":{"lockupMetadataViewModel":{"title":{"content":"Redstone basics"},
              "metadata":{"contentMetadataViewModel":{"metadataRows":[{"metadataParts":[{"text":{"content":"Mumbo Jumbo"}}]}]}}}}}},
          {"reelShelfRenderer":{"items":[
            {"shortsLockupViewModel":{"entityId":"shorts-shelf-item-SHORT1",
              "onTap":{"innertubeCommand":{"reelWatchEndpoint":{"videoId":"SHORT1"}}},
              "thumbnailViewModel":{"thumbnailViewModel":{"image":{"sources":[{"url":"https://i.ytimg.com/s.jpg","width":405}]}}},
              "overlayMetadata":{"primaryText":{"content":"Tiny farm"},"secondaryText":{"content":"2.1M views"}}}}]}},
          {"videoRenderer":{"videoId":"SHORT1","title":{"runs":[{"text":"Tiny farm"}]}}},
          {"videoRenderer":{"videoId":"VID1","title":{"runs":[{"text":"A long video"}]}}}
        ]}
        """#.utf8))
        let results = SearchParser.results(from: json)

        XCTAssertEqual(results.channels.map(\.name), ["Mumbo Jumbo"])
        XCTAssertEqual(results.channels.first?.subscriberText, "9.8M subscribers")
        XCTAssertEqual(results.channels.first?.thumbnailURL?.absoluteString, "https://yt3.ggpht.com/b.jpg")

        XCTAssertEqual(results.playlists.map(\.id), ["PL123"])
        XCTAssertEqual(results.playlists.first?.videoCount, 42)
        XCTAssertEqual(results.playlists.first?.channelName, "Mumbo Jumbo")

        XCTAssertEqual(results.shorts.map(\.id), ["SHORT1"])
        XCTAssertEqual(results.shorts.first?.viewCount, 2_100_000)
        XCTAssertTrue(results.shorts.first?.isShort == true)

        XCTAssertEqual(results.videos.map(\.id), ["VID1"], "Shorts aren't repeated as videos")
    }

    func testPlaylistPageParsesVideos() throws {
        let json = try JSON(data: Data(#"""
        {"metadata":{"playlistMetadataRenderer":{"title":"Redstone basics"}},
         "contents":{"playlistVideoListRenderer":{"contents":[
           {"playlistVideoRenderer":{"videoId":"a","title":{"runs":[{"text":"Part 1"}]},"lengthSeconds":"605",
             "shortBylineText":{"runs":[{"text":"Mumbo Jumbo","navigationEndpoint":{"browseEndpoint":{"browseId":"UCX"}}}]}}},
           {"playlistVideoRenderer":{"videoId":"b","title":{"runs":[{"text":"Part 2"}]},"isPlayable":false}}
         ]}}}
        """#.utf8))
        let page = PlaylistParser.parse(json, id: "PL123")
        XCTAssertEqual(page.playlist.title, "Redstone basics")
        XCTAssertEqual(page.videos.map(\.id), ["a"])
        XCTAssertEqual(page.videos.first?.duration, 605)
        XCTAssertEqual(page.videos.first?.channelId, "UCX")
    }

    func testPlaylistOwnerDropsByPrefixAndMixesAreSkipped() throws {
        XCTAssertEqual(PlaylistParser.withoutByPrefix("by BBlocks"), "BBlocks")
        XCTAssertEqual(PlaylistParser.withoutByPrefix("Lofi Girl"), "Lofi Girl")

        let json = try JSON(data: Data(#"""
        {"contents": [
          {"lockupViewModel": {"contentType": "LOCKUP_CONTENT_TYPE_PLAYLIST", "contentId": "RDabc",
            "metadata": {"lockupMetadataViewModel": {"title": {"content": "Mix - Something"}}}}},
          {"lockupViewModel": {"contentType": "LOCKUP_CONTENT_TYPE_PLAYLIST", "contentId": "PLxyz",
            "metadata": {"lockupMetadataViewModel": {"title": {"content": "Real playlist"}}}}}
        ]}
        """#.utf8))
        XCTAssertEqual(SearchParser.results(from: json).playlists.map(\.id), ["PLxyz"])
    }

    func testContinuationTokenComesFromTheLongestList() throws {
        // A channel page: the About panel's token sits alone in the header,
        // the sort chips carry tokens too, and the grid ends with the real one.
        let json = try JSON(data: Data(#"""
        {"header": {"panel": {"contents": [
            {"continuationItemRenderer": {"continuationEndpoint": {"continuationCommand": {"token": "about"}}}}]}},
         "contents": {"richGridRenderer": {
            "header": {"chips": [{"tapCommand": {"continuationCommand": {"token": "chip"}}}]},
            "contents": [
              {"richItemRenderer": {}}, {"richItemRenderer": {}}, {"richItemRenderer": {}},
              {"continuationItemRenderer": {"continuationEndpoint": {"continuationCommand": {"token": "grid"}}}}]}},
         "sections": [
            {"itemSectionRenderer": {}},
            {"continuationItemViewModel": {"continuationCommand": {"innertubeCommand": {"continuationCommand": {"token": "section"}}}}}]}
        """#.utf8))
        XCTAssertEqual(ContinuationParser.token(in: json), "grid")

        let aboutOnly = try JSON(data: Data(#"""
        {"header": {"contents": [
            {"continuationItemRenderer": {"continuationEndpoint": {"continuationCommand": {"token": "about"}}}}]}}
        """#.utf8))
        XCTAssertNil(ContinuationParser.token(in: aboutOnly))
    }
}
