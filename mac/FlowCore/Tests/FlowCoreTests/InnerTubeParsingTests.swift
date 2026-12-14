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
