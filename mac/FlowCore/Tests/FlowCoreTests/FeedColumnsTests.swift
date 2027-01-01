import XCTest
@testable import FlowCore

final class FeedColumnsTests: XCTestCase {
    func testAutoMatchesAndroid() {
        XCTAssertEqual(FeedColumns.auto.count(width: 200), 1)
        XCTAssertEqual(FeedColumns.auto.count(width: 600), 2)
        XCTAssertEqual(FeedColumns.auto.count(width: 1300), 3)
        // Three would make each card wider than 460, so a fourth is added.
        XCTAssertEqual(FeedColumns.auto.count(width: 1500), 4)
    }

    func testFixedCountWins() {
        XCTAssertEqual(FeedColumns.two.count(width: 2000), 2)
        XCTAssertEqual(FeedColumns(rawValue: "THREE"), .three)
    }
}
