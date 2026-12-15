import XCTest
import FlowCore

/// Hits the real YouTube API. Skipped unless FLOW_LIVE_TESTS=1, because it
/// needs the network and YouTube can change at any time.
/// Run with: FLOW_LIVE_TESTS=1 swift test --filter LiveInnerTubeTests
final class LiveInnerTubeTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["FLOW_LIVE_TESTS"] == "1", "Set FLOW_LIVE_TESTS=1 to run")
    }

    func testSearchReturnsVideos() async throws {
        let videos = try await InnerTube().search("me at the zoo")
        XCTAssertFalse(videos.isEmpty)
    }

    func testPlayerReturnsPlayableSource() async throws {
        let info = try await InnerTube().player(videoId: "jNQXAC9IVRw")
        XCTAssertEqual(info.video.title, "Me at the zoo")
        print("HLS:", info.hlsManifestURL?.absoluteString ?? "none",
              "muxed:", info.muxedFormats.map(\.itag),
              "adaptive:", info.adaptiveFormats.map(\.itag))
        XCTAssertNotNil(info.bestSource())
    }

    func testWatchNextHasRelatedAndComments() async throws {
        let client = InnerTube()
        let next = try await client.watchNext(videoId: "jNQXAC9IVRw")
        XCTAssertFalse(next.related.isEmpty)
        let token = try XCTUnwrap(next.commentsToken, "no comments token")
        let page = try await client.comments(token)
        print("Comments:", page.countText ?? "?", page.comments.prefix(3).map(\.text))
        XCTAssertFalse(page.comments.isEmpty)
        XCTAssertNotNil(page.continuation)
    }
}
