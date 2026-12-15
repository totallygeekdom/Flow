import XCTest
@testable import FlowCore

final class ContinuationTests: XCTestCase {
    func testFindsTokenFromRendererOrViewModel() throws {
        let renderer = try JSON(data: Data(#"""
        {"contents":[{"videoRenderer":{"videoId":"a","title":{"simpleText":"A"}}},
          {"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"NEXT1"}}}}]}
        """#.utf8))
        XCTAssertEqual(ContinuationParser.token(in: renderer), "NEXT1")

        let viewModel = try JSON(data: Data(#"""
        {"items":[{"playlistVideoRenderer":{"videoId":"b"}},
          {"continuationItemViewModel":{"continuationCommand":{"innertubeCommand":{"continuationCommand":{"token":"NEXT2"}}}}}]}
        """#.utf8))
        XCTAssertEqual(ContinuationParser.token(in: viewModel), "NEXT2")

        XCTAssertNil(ContinuationParser.token(in: try JSON(data: Data("{}".utf8))))
    }

    func testSuggestionsParseJSONP() {
        let body = #"window.google.ac.h(["minecr",[["minecraft",0,[512,433]],["minecraft redstone",0,[512]]],{"k":1}])"#
        XCTAssertEqual(SuggestionParser.suggestions(from: Data(body.utf8)), ["minecraft", "minecraft redstone"])
        XCTAssertEqual(SuggestionParser.suggestions(from: Data("garbage".utf8)), [])
    }

    func testSearchResultsAppendSkipsDuplicates() {
        var first = SearchResults(videos: [Video(id: "a", title: "A", channelName: "C")])
        var second = SearchResults(videos: [Video(id: "a", title: "A", channelName: "C"), Video(id: "b", title: "B", channelName: "C")])
        second.continuation = "MORE"
        first.append(second)
        XCTAssertEqual(first.videos.map(\.id), ["a", "b"])
        XCTAssertEqual(first.continuation, "MORE")
    }

    func testLikesWatchLaterAndSavedPlaylistsToggleAndPersist() throws {
        var data = LibraryData()
        let video = Video(id: "v", title: "V", channelName: "C")
        XCTAssertTrue(data.toggleLike(video))
        XCTAssertTrue(data.isLiked("v"))
        XCTAssertFalse(data.toggleLike(video))
        XCTAssertTrue(data.toggleWatchLater(video))
        data.toggleSaved(Playlist(id: "PL", title: "P"))
        XCTAssertTrue(data.isSaved("PL"))

        let encoded = try JSONEncoder().encode(data)
        XCTAssertEqual(try JSONDecoder().decode(LibraryData.self, from: encoded), data)

        let old = try JSONDecoder().decode(LibraryData.self, from: Data(#"{"subscriptions":[],"history":[]}"#.utf8))
        XCTAssertTrue(old.liked.isEmpty && old.watchLater.isEmpty && old.savedPlaylists.isEmpty)
    }
}
