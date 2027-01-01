import XCTest
@testable import FlowCore

final class SettingsSearchTests: XCTestCase {
    private let entries = [
        SettingsSearch.Entry(page: "playback", pageTitle: "Player & playback", title: "Autoplay related videos",
                             summary: "Play a suggested video when nothing is queued"),
        SettingsSearch.Entry(page: "integrations", pageTitle: "Integrations", title: "SponsorBlock",
                             summary: "Skip sponsored segments"),
        SettingsSearch.Entry(page: "playback", pageTitle: "Player & playback", title: "Seek Duration",
                             keywords: ["skip length"]),
    ]

    private func titles(_ query: String) -> [String] {
        SettingsSearch.search(query, in: entries).map(\.title)
    }

    func testKeywordOutranksDescription() {
        XCTAssertEqual(titles("skip"), ["Seek Duration", "SponsorBlock"])
    }

    func testEveryWordMustMatch() {
        XCTAssertEqual(titles("autoplay related"), ["Autoplay related videos"])
        XCTAssertEqual(titles("autoplay sponsor"), [])
    }

    func testPageNameFindsItsSettingsInOrder() {
        XCTAssertEqual(titles("PLAYBACK"), ["Autoplay related videos", "Seek Duration"])
    }

    func testEmptyQueryFindsNothing() {
        XCTAssertEqual(titles("  "), [])
    }
}
