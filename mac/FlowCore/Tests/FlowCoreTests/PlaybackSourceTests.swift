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
}
