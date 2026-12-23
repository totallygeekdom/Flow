import XCTest
@testable import FlowCore

final class InnerTubeParsingTests: XCTestCase {
    private func json(_ string: String) throws -> JSON {
        try JSON(data: Data(string.utf8))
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

}
