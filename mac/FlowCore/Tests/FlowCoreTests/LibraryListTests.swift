import XCTest
@testable import FlowCore

final class LibraryListTests: XCTestCase {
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
