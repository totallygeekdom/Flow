import XCTest
@testable import FlowCore

final class NotesTests: XCTestCase {
    func testSaveDeleteRestoreAndOrder() {
        var data = LibraryData()
        let video = Video(id: "v", title: "A video", channelName: "Someone")
        data.setNote(" 1:00 good bit ", on: video, at: Date(timeIntervalSince1970: 1))
        data.setNote("hello", on: Channel(id: "c", name: "Chan"), at: Date(timeIntervalSince1970: 2))
        XCTAssertEqual(data.notes.map(\.id), ["channel:c", "video:v"])
        XCTAssertEqual(data.notes.last?.info.title, "A video")

        let all = data.notes
        data.deleteNotes(all)
        XCTAssertTrue(data.notes.isEmpty)
        data.restoreNotes(all)
        XCTAssertEqual(data.notes, all)

        data.orderNotes([all[1], all[0]])
        XCTAssertEqual(data.notes.first { $0.id == "video:v" }?.info.position, 0)
        data.setNote("", on: video)
        XCTAssertEqual(data.notes.map(\.id), ["channel:c"])
    }
}
