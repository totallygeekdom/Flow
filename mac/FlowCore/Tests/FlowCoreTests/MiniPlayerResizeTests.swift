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
}
