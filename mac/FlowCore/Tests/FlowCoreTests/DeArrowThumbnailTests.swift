import XCTest
@testable import FlowCore

final class DeArrowThumbnailTests: XCTestCase {
    private let own = URL(string: "https://example.com/own.jpg")!

    private func video(duration: TimeInterval?) -> Video {
        Video(id: "abc", title: "T", channelName: "C", duration: duration, thumbnailURL: own)
    }

    private func thumbnail(_ video: Video, answered: Bool) -> URL? {
        DeArrow.cardThumbnail(for: video, branding: nil, answered: answered, enabled: true, thumbnailsOnly: true)
    }

    func testThumbnailsOnlyNeverShowsTheUploadersPicture() {
        XCTAssertNil(thumbnail(video(duration: 60), answered: false))
        XCTAssertEqual(thumbnail(video(duration: 60), answered: true)?.absoluteString, "https://i.ytimg.com/vi/abc/hq2.jpg")
    }

    func testLiveKeepsItsOwnPicture() {
        XCTAssertEqual(thumbnail(video(duration: nil), answered: false), own)
    }
}
