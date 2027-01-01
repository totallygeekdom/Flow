import XCTest
@testable import FlowCore

final class ProfileStorageTests: XCTestCase {
    private let base = FileManager.default.temporaryDirectory
        .appendingPathComponent("profiles-\(UUID().uuidString)", isDirectory: true)

    override func tearDown() {
        try? FileManager.default.removeItem(at: base)
    }

    func testTheDefaultProfileStaysWhereTheLibraryAlreadyIs() {
        XCTAssertEqual(ProfileStorage.folder(of: .init(id: "abc", isDefault: true), in: base), base)
        XCTAssertEqual(ProfileStorage.folder(of: .init(id: "abc", isDefault: false), in: base).path,
                       base.appendingPathComponent("Profiles/abc").path)
    }

    func testIdsThatCouldLeaveTheirFolderAreRefused() {
        for id in ["", "..", "a/b", "é", String(repeating: "a", count: 65)] {
            XCTAssertFalse(ProfileStorage.isSafe(id), id)
        }
        XCTAssertTrue(ProfileStorage.isSafe("1B4E28BA-2fa1-11d2"))
    }

    func testACopyCarriesOnlyTheTickedParts() throws {
        var library = LibraryData()
        library.subscriptions = [Channel(id: "c", name: "Channel")]
        library.videoNotes = ["v": "note"]
        let groups = base.appendingPathComponent("Subscriptions/subscription_groups.json")
        try FileManager.default.createDirectory(at: groups.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("[]".utf8).write(to: groups)

        try ProfileSeed.write("new", parts: [.subscriptions], library: library, from: base, in: base)

        let folder = ProfileStorage.ownFolder("new", in: base)
        let copy = JSONFileStore<LibraryData>(filename: "library.json", directory: folder).load()
        XCTAssertEqual(copy?.subscriptions, library.subscriptions)
        XCTAssertEqual(copy?.videoNotes, [:])
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: folder.appendingPathComponent("Subscriptions/subscription_groups.json").path))
    }

    func testCopiedSettingsLeaveOutDeviceSettingsAndState() {
        let source: [String: Any] = ["autoplay": false, "preferredQuality": "720p", "onboardingDone": true,
                                     "NSWindow Frame main": "0 0"]
        let copied = ProfileSeed.settings(from: source, parts: [.settings])
        XCTAssertEqual(copied.keys.sorted(), ["autoplay", "onboardingDone"])
        XCTAssertEqual(copied["onboardingDone"] as? Bool, false)
    }
}
