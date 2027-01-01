import XCTest
@testable import FlowCore

final class BackSwipeEngineTests: XCTestCase {
    private var offsets: [Double] = []
    private var completed = 0
    private var cancelled = 0

    /// An engine half way through a swipe.
    private func swiping() -> BackSwipeEngine {
        let engine = BackSwipeEngine()
        engine.canGoBack = { true }
        engine.pageWidth = { 1000 }
        engine.setOffset = { self.offsets.append($0) }
        engine.complete = { self.completed += 1 }
        engine.cancel = { self.cancelled += 1 }
        _ = send(engine, .began)
        XCTAssertTrue(send(engine, .changed, dx: 400))
        XCTAssertEqual(engine.mode, .swiping)
        return engine
    }

    private func send(_ engine: BackSwipeEngine, _ phase: ScrollSample.Phase, dx: Double = 0) -> Bool {
        engine.process(ScrollSample(phase: phase, dx: dx), startsOverSidewaysScroller: false)
    }

    func testInterruptedSwipeSnapsBackOnce() {
        let engine = swiping()
        engine.interrupt("menu")
        engine.interrupt("menu")
        XCTAssertEqual(cancelled, 1)
        // The rest of the gesture moves nothing, and its end does nothing.
        XCTAssertFalse(send(engine, .changed, dx: 100))
        XCTAssertFalse(send(engine, .ended))
        XCTAssertEqual(offsets, [400])
        XCTAssertEqual(completed, 0)
    }

    func testNewGestureEndsOneThatNeverEnded() {
        let engine = swiping()
        _ = send(engine, .began)
        XCTAssertEqual(cancelled, 1)
    }

    func testStalledSwipeCanCarryOn() {
        let engine = swiping()
        engine.stall()
        XCTAssertEqual(cancelled, 1)
        XCTAssertTrue(send(engine, .changed, dx: 500))
        XCTAssertTrue(send(engine, .ended))
        XCTAssertEqual(completed, 1)
    }

    func testNothingToInterruptWhenNotSwiping() {
        let engine = BackSwipeEngine()
        engine.cancel = { self.cancelled += 1 }
        engine.interrupt("menu")
        engine.stall()
        XCTAssertEqual(cancelled, 0)
    }
}
