import XCTest
@testable import FlowCore

final class VideoTests: XCTestCase {
    func testFormattedDurationUnderAnHour() {
        let video = Video(id: "a", title: "t", channelName: "c", duration: 245)
        XCTAssertEqual(video.formattedDuration, "4:05")
    }

    func testFormattedDurationOverAnHour() {
        let video = Video(id: "a", title: "t", channelName: "c", duration: 3723)
        XCTAssertEqual(video.formattedDuration, "1:02:03")
    }

    func testFormattedDurationMissing() {
        let video = Video(id: "a", title: "t", channelName: "c")
        XCTAssertNil(video.formattedDuration)
    }

    func testSidebarShortcutsAreSequential() {
        XCTAssertEqual(SidebarItem.allCases.map(\.shortcutNumber), [1, 2, 3, 4, 5, 6])
    }

    func testUserPlaylists() {
        var data = LibraryData()
        let id = data.createPlaylist(named: "  Redstone  ")
        XCTAssertEqual(data.userPlaylists.first?.name, "Redstone")
        let video = Video(id: "a", title: "t", channelName: "c")
        XCTAssertTrue(data.togglePlaylistMembership(video, in: id))
        XCTAssertEqual(data.userPlaylists.first?.videos.map(\.id), ["a"])
        XCTAssertFalse(data.togglePlaylistMembership(video, in: id))
        data.renamePlaylist(id, to: "Logic")
        XCTAssertEqual(data.userPlaylists.first?.name, "Logic")
        data.deletePlaylist(id)
        XCTAssertTrue(data.userPlaylists.isEmpty)
    }
}
