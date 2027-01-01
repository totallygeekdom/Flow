import XCTest
@testable import FlowCore

final class MiniTuckTests: XCTestCase {
    func testOffFraction() {
        XCTAssertEqual(MiniTuck.offFraction(x: 500, width: 320, container: 1000), 0)
        // Half past the right side, then half past the left.
        XCTAssertEqual(MiniTuck.offFraction(x: 1000, width: 320, container: 1000), 0.5)
        XCTAssertEqual(MiniTuck.offFraction(x: 0, width: 320, container: 1000), 0.5)
        XCTAssertEqual(MiniTuck.offFraction(x: 2000, width: 320, container: 1000), 1)
    }

    func testRestsWhollyPastItsSide() {
        for side in [MiniTuck.Side.left, .right] {
            let x = MiniTuck.restX(side, width: 320, container: 1000)
            XCTAssertEqual(MiniTuck.offFraction(x: x, width: 320, container: 1000), 1)
        }
    }

    func testPulledOutOnlyInwards() {
        XCTAssertTrue(MiniTuck.pullsOut(.right, translation: -60, velocity: 0, width: 320))
        XCTAssertTrue(MiniTuck.pullsOut(.left, translation: 60, velocity: 0, width: 320))
        XCTAssertFalse(MiniTuck.pullsOut(.right, translation: -20, velocity: 0, width: 320))
        XCTAssertFalse(MiniTuck.pullsOut(.right, translation: 200, velocity: 2000, width: 320))
        XCTAssertTrue(MiniTuck.pullsOut(.left, translation: 10, velocity: 1200, width: 320))
    }
}
