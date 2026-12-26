import XCTest
@testable import FlowCore

final class MiniPlayerResizeTests: XCTestCase {
    private typealias Resize = MiniPlayerResize

    private func start(width: CGFloat, progress: CGFloat, drawer: CGFloat = 0, open: Bool = false) -> Resize.Start {
        let height = Resize.playerHeight(at: progress, width: width) + drawer
        return Resize.Start(size: CGSize(width: width, height: height), progress: progress,
                            drawer: drawer, hasDrawer: open)
    }

    func testTopOrBottomEdgeNeverChangesTheWidth() {
        for width in [320, 371, 480, 640, 960] as [CGFloat] {
            for progress in [0, 1] as [CGFloat] {
                for (drawer, open) in [(0, false), (0, true), (420, true)] as [(CGFloat, Bool)] {
                    let from = start(width: width, progress: progress, drawer: drawer, open: open)
                    for down in stride(from: -900, through: 900, by: 7) as StrideThrough<CGFloat> {
                        // Straight, and with the pointer drifting sideways.
                        for across in [0, 0.4, -3, 7] as [CGFloat] where down != 0 || across == 0 {
                            let to = CGSize(width: width + across, height: from.size.height + down)
                            let result = Resize.dragged(from: from, to: to)
                            XCTAssertEqual(result.width, width, "width \(width) progress \(progress) down \(down)")
                        }
                    }
                }
            }
        }
    }

    func testPullingPastTheArtworkStopsThere() {
        let from = start(width: 320, progress: 1)
        let result = Resize.dragged(from: from, to: CGSize(width: 320, height: from.size.height + 300))
        XCTAssertEqual(result, Resize.Outcome(width: 320, progress: 1, drawer: 0))
        XCTAssertEqual(result.height, 180)
    }

    func testSideEdgeKeepsTheArtworkSixteenByNine() {
        let from = start(width: 320, progress: 1)
        let result = Resize.dragged(from: from, to: CGSize(width: 480, height: from.size.height))
        XCTAssertEqual(result.width, 480)
        XCTAssertEqual(result.height, 270)
    }

    func testSideEdgeLeavesTheSmallPlayerItsHeight() {
        let from = start(width: 320, progress: 0)
        let result = Resize.dragged(from: from, to: CGSize(width: 500, height: 154))
        XCTAssertEqual(result, Resize.Outcome(width: 500, progress: 0, drawer: 0))
    }

    func testBottomEdgeSizesTheDrawerBeforeTheArtwork() {
        let from = start(width: 320, progress: 1, drawer: 420, open: true)
        let shorter = Resize.dragged(from: from, to: CGSize(width: 320, height: from.size.height - 100))
        XCTAssertEqual(shorter, Resize.Outcome(width: 320, progress: 1, drawer: 320))
        let small = Resize.dragged(from: from, to: CGSize(width: 320, height: 100))
        XCTAssertEqual(small, Resize.Outcome(width: 320, progress: 0, drawer: 0))
    }

    func testPullingPastTheArtworkOpensTheDrawerFromNothing() {
        // Opened at no height when the drag starts, from the small player.
        let from = start(width: 320, progress: 0, drawer: 0, open: true)
        let atArtwork = Resize.dragged(from: from, to: CGSize(width: 320, height: 180))
        XCTAssertEqual(atArtwork, Resize.Outcome(width: 320, progress: 1, drawer: 0))
        let past = Resize.dragged(from: from, to: CGSize(width: 320, height: 430))
        XCTAssertEqual(past, Resize.Outcome(width: 320, progress: 1, drawer: 250))
    }

    func testReleaseClosesASliverOfDrawer() {
        let sliver = Resize.Outcome(width: 320, progress: 1, drawer: 79)
        XCTAssertEqual(Resize.released(sliver, hasDrawer: true), Resize.Outcome(width: 320, progress: 1, drawer: 0))
        let kept = Resize.Outcome(width: 320, progress: 1, drawer: 80)
        XCTAssertEqual(Resize.released(kept, hasDrawer: true), kept)
    }

    func testReleaseKeepsTheArtworkFromAboutAThird() {
        for (progress, settled) in [(0.28, 0), (0.45, 1), (0.7, 1)] as [(CGFloat, CGFloat)] {
            let left = Resize.Outcome(width: 480, progress: progress, drawer: 0)
            let result = Resize.released(left, hasDrawer: false)
            XCTAssertEqual(result.progress, settled)
            XCTAssertEqual(result.width, 480)
        }
    }

    func testDrawerToPull() {
        XCTAssertEqual(Resize.drawerToPull(last: .queue, hasQueue: true, hasTranscript: true), .queue)
        XCTAssertEqual(Resize.drawerToPull(last: .queue, hasQueue: false, hasTranscript: true), .transcript)
        XCTAssertEqual(Resize.drawerToPull(last: .transcript, hasQueue: true, hasTranscript: true), .transcript)
        XCTAssertEqual(Resize.drawerToPull(last: .transcript, hasQueue: true, hasTranscript: false), .queue)
        XCTAssertNil(Resize.drawerToPull(last: .queue, hasQueue: false, hasTranscript: false))
    }
}
