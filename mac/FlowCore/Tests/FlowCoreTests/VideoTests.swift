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

    func testDeArrowPolicy() throws {
        let json = #"{"titles":[{"title":"Plain >Title","original":false,"votes":3,"locked":false},{"title":"Orig","original":true,"votes":9,"locked":false}],"thumbnails":[{"timestamp":12.5,"original":false,"votes":-2,"locked":false},{"timestamp":null,"original":true,"votes":1,"locked":false}]}"#
        let response = try JSONDecoder().decode(DeArrow.Response.self, from: Data(json.utf8))
        let branding = try XCTUnwrap(DeArrow.resolve(response, videoId: "abc"))
        XCTAssertEqual(branding.title, "Plain Title")
        // The only non-voted-down thumbnail is the original one, so keep YouTube's.
        XCTAssertNil(branding.thumbnailURL)
        let real = try JSONDecoder().decode(DeArrow.Response.self, from: Data(#"{"titles":[],"thumbnails":[{"timestamp":4,"original":false,"votes":0,"locked":false}]}"#.utf8))
        XCTAssertEqual(DeArrow.resolve(real, videoId: "abc")?.thumbnailURL?.absoluteString,
                       "https://dearrow-thumb.ajay.app/api/v1/getThumbnail?videoID=abc&time=4.0")
    }

    func testUnplayableAndHiddenShorts() throws {
        var data = LibraryData()
        data.markUnplayable("a"); data.markUnplayable("a")
        XCTAssertEqual(data.unplayableVideoIds, ["a"])
        let channel = Channel(id: "UC1", name: "One")
        data.setShortsHidden(true, for: channel)
        XCTAssertTrue(data.hidesShorts(from: "UC1"))
        let reloaded = try JSONDecoder().decode(LibraryData.self, from: JSONEncoder().encode(data))
        XCTAssertTrue(reloaded.hidesShorts(from: "UC1"))
        XCTAssertEqual(reloaded.unplayableVideoIds, ["a"])
        data.setShortsHidden(false, for: channel)
        XCTAssertFalse(data.hidesShorts(from: "UC1"))
    }

    func testSavedShorts() {
        var data = LibraryData()
        let short = Video(id: "s1", title: "t", channelName: "c")
        XCTAssertFalse(data.isSavedShort("s1"))
        XCTAssertTrue(data.toggleSavedShort(short))
        XCTAssertTrue(data.isSavedShort("s1"))
        XCTAssertEqual(data.userPlaylists.count, 1)
        XCTAssertFalse(data.toggleSavedShort(short))
        XCTAssertEqual(data.userPlaylists.count, 1)
    }

    func testBackSwipeTracker() {
        var swipe = BackSwipeTracker()
        // A sideways swipe fires once.
        XCTAssertFalse(swipe.add(dx: 30, dy: 2))
        XCTAssertTrue(swipe.add(dx: 40, dy: 3))
        XCTAssertFalse(swipe.add(dx: 40, dy: 3))
        // Ordinary vertical scrolling never does.
        swipe.begin()
        for _ in 0..<20 { XCTAssertFalse(swipe.add(dx: 4, dy: 30)) }
        // Swiping left (the other way) never does.
        swipe.begin()
        XCTAssertFalse(swipe.add(dx: -200, dy: 0))
        // A new gesture can fire again.
        swipe.begin()
        XCTAssertTrue(swipe.add(dx: 100, dy: 10))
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
