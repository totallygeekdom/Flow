import XCTest
@testable import FlowCore

final class PlaybackSourceTests: XCTestCase {
    private func format(_ itag: Int, _ mime: String, _ bitrate: Int, height: Int? = nil, isDefault: Bool = true) -> StreamFormat {
        StreamFormat(itag: itag, url: URL(string: "https://v.example/\(itag)")!, mimeType: mime, bitrate: bitrate,
                     width: height.map { $0 * 16 / 9 }, height: height, qualityLabel: nil, isDefaultAudioTrack: isDefault)
    }

    private var info: PlayerInfo {
        PlayerInfo(
            video: Video(id: "abc", title: "T", channelName: "A"), description: "", isLive: false, hlsManifestURL: nil,
            muxedFormats: [format(18, #"video/mp4; codecs="avc1.42001E, mp4a.40.2""#, 500_000, height: 360)],
            adaptiveFormats: [
                format(137, #"video/mp4; codecs="avc1.640028""#, 4_000_000, height: 1080),
                format(136, #"video/mp4; codecs="avc1.4d401f""#, 2_000_000, height: 720),
                format(313, #"video/webm; codecs="vp9""#, 9_000_000, height: 2160),
                format(140, #"audio/mp4; codecs="mp4a.40.2""#, 130_000),
                format(141, #"audio/mp4; codecs="mp4a.40.2""#, 250_000, isDefault: false),
            ])
    }

    func testBestSourcePicksH264AtPreferredHeightAndDefaultAudio() {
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

    func testBestSourcePrefersHLS() {
        var info = info
        info.hlsManifestURL = URL(string: "https://manifest.example/hls.m3u8")
        XCTAssertEqual(info.bestSource(), .hls(URL(string: "https://manifest.example/hls.m3u8")!))
    }

    func testQualityClassIsTheNumberYouTubeShows() {
        func size(_ width: Int, _ height: Int) -> Int? {
            StreamFormat(itag: 1, url: URL(string: "https://v.example/1")!, mimeType: "video/mp4", bitrate: 1,
                         width: width, height: height, qualityLabel: nil, isDefaultAudioTrack: true).qualityClass
        }
        XCTAssertEqual(size(1920, 1080), 1080)
        XCTAssertEqual(size(1080, 1920), 1080)
        XCTAssertEqual(size(1920, 800), 1080)
        XCTAssertEqual(size(854, 480), 480)
        XCTAssertEqual(size(1440, 1080), 1080)
    }

    func testLowerPicturesStepDownOneQualityAtATime() {
        func picture(_ itag: Int, _ height: Int, _ bitrate: Int) -> StreamFormat {
            StreamFormat(itag: itag, url: URL(string: "https://v.example/\(itag)")!,
                         mimeType: "video/mp4; codecs=\"avc1\"", bitrate: bitrate, width: height * 16 / 9,
                         height: height, qualityLabel: nil, isDefaultAudioTrack: true)
        }
        let info = PlayerInfo(
            video: Video(id: "abc", title: "T", channelName: "A"), description: "", isLive: false, hlsManifestURL: nil,
            muxedFormats: [], adaptiveFormats: [picture(1, 1080, 5), picture(2, 360, 2), picture(3, 720, 3), picture(4, 720, 4)])
        XCTAssertEqual(info.lowerPictures(than: info.adaptiveFormats[0]).map(\.itag), [4, 2])
    }
}
