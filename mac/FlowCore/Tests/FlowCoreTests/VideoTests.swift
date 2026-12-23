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

    // MARK: Back swipe

    private final class SwipeRig {
        let engine = BackSwipeEngine()
        var offset = 0.0
        var completed = 0
        var cancelled = 0
        var theaterLeft = 0
        init(canGoBack: Bool = true, theater: Bool = false) {
            engine.canGoBack = { canGoBack }
            engine.isTheaterMode = { theater }
            engine.pageWidth = { 1000 }
            engine.setOffset = { [unowned self] in offset = $0 }
            engine.complete = { [unowned self] in completed += 1 }
            engine.cancel = { [unowned self] in cancelled += 1 }
            engine.leaveTheaterMode = { [unowned self] in theaterLeft += 1 }
        }
        @discardableResult
        func send(_ phase: ScrollSample.Phase, momentum: ScrollSample.Phase = [], dx: Double = 0, dy: Double = 0, scroller: Bool = false) -> Bool {
            engine.process(ScrollSample(phase: phase, momentumPhase: momentum, dx: dx, dy: dy), startsOverSidewaysScroller: scroller)
        }
    }

    func testBackSwipeFollowsFingersThenCompletes() {
        let rig = SwipeRig()
        rig.send(.mayBegin)
        XCTAssertTrue(rig.send(.began, dx: 20, dy: 1))
        XCTAssertEqual(rig.offset, 20)
        XCTAssertTrue(rig.send(.changed, dx: 150, dy: 3))
        XCTAssertEqual(rig.offset, 170)
        XCTAssertTrue(rig.send(.changed, dx: 200, dy: 3))
        XCTAssertEqual(rig.offset, 370)
        XCTAssertTrue(rig.send(.ended))
        XCTAssertEqual(rig.completed, 1)
        XCTAssertEqual(rig.cancelled, 0)
        // Momentum after the lift is swallowed, until it ends.
        XCTAssertTrue(rig.send([], momentum: .changed, dx: 30))
        XCTAssertTrue(rig.send([], momentum: .ended))
        XCTAssertFalse(rig.send([], momentum: .changed, dx: 30))
    }

    func testBackSwipeLetGoEarlyCancels() {
        let rig = SwipeRig()
        rig.send(.began, dx: 30, dy: 0)
        rig.send(.changed, dx: 40, dy: 0)
        rig.send(.changed, dx: -20, dy: 0)   // slowing back
        rig.send(.changed, dx: -20, dy: 0)
        XCTAssertTrue(rig.send(.ended))
        XCTAssertEqual(rig.cancelled, 1)
        XCTAssertEqual(rig.completed, 0)
    }

    func testBackSwipeIgnoresVerticalScrollingAndSidewaysRows() {
        let vertical = SwipeRig()
        vertical.send(.began, dx: 2, dy: 30)
        XCTAssertFalse(vertical.send(.changed, dx: 3, dy: 40))
        XCTAssertEqual(vertical.offset, 0)
        XCTAssertFalse(vertical.send(.ended))

        let row = SwipeRig()
        XCTAssertFalse(row.send(.began, dx: 50, dy: 0, scroller: true))
        XCTAssertFalse(row.send(.changed, dx: 80, dy: 0))
        XCTAssertEqual(row.offset, 0)
    }

    func testBackSwipeNeedsAPageToGoBackTo() {
        let rig = SwipeRig(canGoBack: false)
        XCTAssertFalse(rig.send(.began, dx: 100, dy: 0))
        XCTAssertFalse(rig.send(.changed, dx: 100, dy: 0))
        XCTAssertEqual(rig.offset, 0)

        let theater = SwipeRig(canGoBack: true, theater: true)
        theater.send(.began, dx: 50, dy: 0)
        theater.send(.changed, dx: 60, dy: 0)
        XCTAssertEqual(theater.theaterLeft, 1)
        XCTAssertEqual(theater.offset, 0)
    }

    func testLikeAndDislikeAreExclusive() throws {
        var data = LibraryData()
        let video = Video(id: "v", title: "t", channelName: "c")
        data.toggleLike(video)
        XCTAssertTrue(data.toggleDislike("v"))
        XCTAssertFalse(data.isLiked("v"))
        XCTAssertTrue(data.isDisliked("v"))
        data.toggleLike(video)
        XCTAssertFalse(data.isDisliked("v"))
        XCTAssertFalse(try JSONDecoder().decode(LibraryData.self, from: JSONEncoder().encode(data)).isDisliked("v"))
        XCTAssertTrue(data.toggleDislike("v"))
        XCTAssertFalse(data.toggleDislike("v"))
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

final class CaptionChoiceTests: XCTestCase {
    private let url = URL(string: "https://example.com/t?lang=en")!

    private func track(_ code: String, auto: Bool = false, translatable: Bool = false) -> CaptionTrack {
        var track = CaptionTrack(languageCode: code, name: code, baseURL: url, isAutomatic: auto)
        track.isTranslatable = translatable
        return track
    }

    func testAutomaticChoiceFollowsAndroid() {
        let tracks = [track("de", auto: true), track("fr"), track("en-GB"), track("en", auto: true)]
        XCTAssertEqual(CaptionParser.automaticChoice(tracks, language: "en"), tracks[3])
        XCTAssertEqual(CaptionParser.automaticChoice(tracks, language: "en-US"), tracks[2])
        XCTAssertEqual(CaptionParser.automaticChoice(tracks, language: "ja"), tracks[1])
        XCTAssertEqual(CaptionParser.automaticChoice(tracks, language: "none"), tracks[1])
    }

    func testTranslationOnlyWhenTheLanguageIsMissing() {
        let tracks = [track("en", auto: true, translatable: true)]
        let translated = CaptionParser.translation(of: tracks, offered: ["ar", "es"], into: "es")
        XCTAssertEqual(translated?.languageCode, "es")
        XCTAssertEqual(translated?.isTranslated, true)
        XCTAssertTrue(translated?.baseURL.absoluteString.contains("tlang=es") ?? false)
        XCTAssertNil(CaptionParser.translation(of: tracks, offered: ["en"], into: "en"))
        XCTAssertNil(CaptionParser.translation(of: tracks, offered: ["es"], into: "none"))
        XCTAssertNil(CaptionParser.translation(of: tracks, offered: ["es"], into: "ja"))
    }

    func testAuthoredCaptionsKeepLinesAndOverlap() {
        let json = #"{"events":[{"tStartMs":0,"dDurationMs":4000,"segs":[{"utf8":"one\ntwo"}]},{"tStartMs":2000,"dDurationMs":4000,"segs":[{"utf8":"three"}]}]}"#
        let cues = CaptionParser.cues(from: Data(json.utf8), automatic: false)
        XCTAssertEqual(CaptionParser.text(in: cues, at: 1), "one\ntwo")
        XCTAssertEqual(CaptionParser.text(in: cues, at: 3), "one\ntwo\nthree")
        XCTAssertEqual(CaptionParser.text(in: cues, at: 5), "three")
        XCTAssertNil(CaptionParser.text(in: cues, at: 7))
    }
}

final class WatchActionTests: XCTestCase {
    func testDefaultRowFoldsCopyIntoShare() {
        XCTAssertEqual(WatchAction.row(order: "", hidden: "", combineShare: true, notes: false, markWatched: true),
                       [.likeDislike, .save, .download, .watched, .share])
    }

    func testSavedOrderKeepsUnseenButtonsBesideTheirNeighbour() {
        XCTAssertEqual(WatchAction.ordered("SHARE,LIKE_DISLIKE").prefix(4),
                       [.share, .copyLink, .copyAtTime, .note])
    }

    func testMarkWatched() {
        var data = LibraryData()
        let video = Video(id: "a", title: "t", channelName: "c")
        data.setWatched(true, video: video)
        XCTAssertTrue(data.isWatched("a"))
        data.setWatched(false, video: video)
        XCTAssertFalse(data.isWatched("a"))
    }
}
