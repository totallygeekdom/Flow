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

    private func side(_ from: Resize.Start, to width: CGFloat) -> Resize.Outcome {
        Resize.dragged(from: from, to: CGSize(width: width, height: from.size.height))
    }

    func testWideningWithOnlyTheArtworkGrowsTheHeight() {
        for open in [false, true] {
            let result = side(start(width: 320, progress: 1, open: open), to: 480)
            XCTAssertEqual(result, Resize.Outcome(width: 480, progress: 1, drawer: 0))
            XCTAssertEqual(result.height, 270)
        }
    }

    func testNarrowingKeepsTheHeightAndTheDrawerTakesWhatIsFreed() {
        // Nothing open: the drawer was put there, at no height, when the drag started.
        let artwork = side(start(width: 480, progress: 1, open: true), to: 320)
        XCTAssertEqual(artwork, Resize.Outcome(width: 320, progress: 1, drawer: 90))
        XCTAssertEqual(artwork.height, 270)
        let open = side(start(width: 480, progress: 1, drawer: 200, open: true), to: 320)
        XCTAssertEqual(open, Resize.Outcome(width: 320, progress: 1, drawer: 290))
    }

    func testWideningUsesUpTheDrawerBeforeGrowing() {
        let from = start(width: 320, progress: 1, drawer: 200, open: true)
        let within = side(from, to: 480)
        XCTAssertEqual(within, Resize.Outcome(width: 480, progress: 1, drawer: 110))
        XCTAssertEqual(within.height, 380)
        let past = side(from, to: 960)
        XCTAssertEqual(past, Resize.Outcome(width: 960, progress: 1, drawer: 0))
        XCTAssertEqual(past.height, 540)
    }

    func testSideEdgeNeverMakesTheWindowShorterThanItWasOrTheArtwork() {
        for width in [320, 480, 960] as [CGFloat] {
            for drawer in [0, 100, 420] as [CGFloat] {
                let from = start(width: width, progress: 1, drawer: drawer, open: true)
                for to in stride(from: 320, through: 960, by: 13) as StrideThrough<CGFloat> {
                    XCTAssertEqual(side(from, to: to).height, max(from.size.height, to * 9 / 16), accuracy: 0.001,
                                   "width \(width) drawer \(drawer) to \(to)")
                }
            }
        }
    }

    func testCornerDragFollowsBothAndNeverCutsTheArtwork() {
        let from = start(width: 480, progress: 1, drawer: 200, open: true)
        let out = Resize.dragged(from: from, to: CGSize(width: 640, height: 570))
        XCTAssertEqual(out, Resize.Outcome(width: 640, progress: 1, drawer: 210))
        let flat = Resize.dragged(from: from, to: CGSize(width: 800, height: 300))
        XCTAssertEqual(flat, Resize.Outcome(width: 800, progress: 1, drawer: 0))
    }

    func testGrowingFromASideStaysCentredAndOnTheScreen() {
        let screen = CGRect(x: 0, y: 50, width: 1400, height: 800)
        let middle = CGRect(x: 100, y: 400, width: 320, height: 180)
        XCTAssertEqual(Resize.top(growing: middle, to: 280, on: screen), 630)
        // Against the top, it grows downwards only.
        let high = CGRect(x: 100, y: 670, width: 320, height: 180)
        XCTAssertEqual(Resize.top(growing: high, to: 400, on: screen), 850)
        // Against the bottom, upwards only.
        let low = CGRect(x: 100, y: 50, width: 320, height: 180)
        XCTAssertEqual(Resize.top(growing: low, to: 400, on: screen), 450)
        // No taller: the top stays put.
        XCTAssertEqual(Resize.top(growing: middle, to: 180, on: screen), 580)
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
