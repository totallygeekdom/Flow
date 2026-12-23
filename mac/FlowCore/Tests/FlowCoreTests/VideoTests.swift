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

    func testBlockedChannels() throws {
        var data = LibraryData()
        data.blockChannel(Channel(id: "UC1", name: "One"))
        data.blockChannel(Channel(id: "UC1", name: "One"))
        XCTAssertEqual(data.blockedChannels.count, 1)
        XCTAssertTrue(data.isBlocked("UC1"))
        XCTAssertFalse(data.isBlocked(nil))
        let reloaded = try JSONDecoder().decode(LibraryData.self, from: JSONEncoder().encode(data))
        XCTAssertTrue(reloaded.isBlocked("UC1"))
        data.unblockChannel("UC1")
        XCTAssertFalse(data.isBlocked("UC1"))
    }

    func testCaptionCues() throws {
        let json = #"{"events":[{"tStartMs":0,"dDurationMs":1000},{"tStartMs":1000,"dDurationMs":2000,"segs":[{"utf8":"Hello "},{"utf8":"world"}]},{"tStartMs":4000,"dDurationMs":1000,"segs":[{"utf8":"Bye"}]}]}"#
        let cues = CaptionParser.cues(from: Data(json.utf8))
        XCTAssertEqual(cues.map(\.text), ["Hello world", "Bye"])
        XCTAssertEqual(CaptionParser.cue(in: cues, at: 1.5)?.text, "Hello world")
        XCTAssertNil(CaptionParser.cue(in: cues, at: 3.5))
        XCTAssertEqual(CaptionParser.cue(in: cues, at: 4.2)?.text, "Bye")
        XCTAssertNil(CaptionParser.cue(in: cues, at: 0.5))

        let rolling = #"{"events":[{"tStartMs":0,"dDurationMs":4000,"segs":[{"utf8":"a"}]},{"tStartMs":2000,"dDurationMs":4000,"segs":[{"utf8":"b"}]}]}"#
        XCTAssertEqual(CaptionParser.cues(from: Data(rolling.utf8)).map(\.end), [2, 6])
    }

    func testCaptionTrackOrder() {
        let url = URL(string: "https://example.com")!
        let tracks = [
            CaptionTrack(languageCode: "ar", name: "Arabic", baseURL: url),
            CaptionTrack(languageCode: "en", name: "English (auto)", baseURL: url, isAutomatic: true),
            CaptionTrack(languageCode: "en", name: "English", baseURL: url),
            CaptionTrack(languageCode: "de", name: "German", baseURL: url),
        ]
        XCTAssertEqual(CaptionParser.ordered(tracks, preferredLanguage: "de").map(\.name),
                       ["German", "English", "English (auto)", "Arabic"])
    }
}
