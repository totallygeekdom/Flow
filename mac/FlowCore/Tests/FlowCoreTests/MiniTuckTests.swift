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

    func testThePointerHidesByItsDistanceFromTheNearerSide() {
        XCTAssertEqual(MiniTuck.pointer(x: 500, container: 1000).fraction, 0)
        XCTAssertEqual(MiniTuck.pointer(x: 976, container: 1000).fraction, 0)
        XCTAssertEqual(MiniTuck.pointer(x: 988, container: 1000).fraction, 0.5)
        XCTAssertEqual(MiniTuck.pointer(x: 12, container: 1000).fraction, 0.5)
        XCTAssertEqual(MiniTuck.pointer(x: 12, container: 1000).side, .left)
        XCTAssertEqual(MiniTuck.pointer(x: 1040, container: 1000).fraction, 1)
        XCTAssertEqual(MiniTuck.pointer(x: -40, container: 1000).fraction, 1)
        XCTAssertTrue(MiniTuck.tucks(0.5))
        XCTAssertFalse(MiniTuck.tucks(0.4))
    }

    func testATuckedPictureComesOutWhenDraggedInwards() {
        XCTAssertTrue(MiniTuck.dragsOut(.right, translation: -10, velocity: 0))
        XCTAssertTrue(MiniTuck.dragsOut(.left, translation: 10, velocity: 0))
        XCTAssertFalse(MiniTuck.dragsOut(.right, translation: 0, velocity: 0))
    }
}
