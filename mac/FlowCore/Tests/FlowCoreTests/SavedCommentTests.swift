import XCTest
@testable import FlowCore

final class SavedCommentTests: XCTestCase {
    private func saved(_ id: String, at: Int64, text: String = "Nice video") -> SavedComment {
        let comment = Comment(id: id, author: "@sam", text: text, publishedText: "2 years ago", likeText: "3")
        return SavedComment(comment, on: SavedCommentTarget(id: "v", kind: .short, title: "Cats"),
                            publishedAt: 1, savedAt: at)
    }

    func testNewestSaveFirstAndSearch() {
        var library = LibraryData()
        library.restoreSavedComments([saved("a", at: 1), saved("b", at: 2, text: "Great")])
        XCTAssertEqual(library.savedComments.map(\.id), ["b", "a"])
        XCTAssertEqual(library.savedComments.matching("cats nice").map(\.id), ["a"])
        library.removeSavedComment("b")
        XCTAssertFalse(library.hasSavedComment("b"))
    }

    func testAndroidRowDecodes() throws {
        let row = try JSONEncoder().encode(saved("a", at: 5))
        let back = try JSONDecoder().decode(SavedComment.self, from: row)
        XCTAssertEqual(back.kind, .short)
        XCTAssertEqual(back.comment(age: "now").likeText, "3")
    }
}
