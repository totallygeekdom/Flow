import XCTest
@testable import FlowCore

final class MasterBackupTests: XCTestCase {
    func testEachProfileComesBackOutOfACombinedBackup() throws {
        let main = ZipWriter.archive([("app_data.json", Data("main".utf8))])
        let kids = ZipWriter.archive([("app_data.json", Data("kids".utf8))])
        let avatar = MasterBackup.Avatar(kind: "initial", emoji: "", photoVersion: 0)
        let profiles = ["a", "b", "c"].map { MasterBackup.Profile(id: $0, name: $0, colorKey: "blue", avatar: avatar) }

        let combined = try MasterBackup.combine(slices: ["a": main, "b": kids], profiles: profiles,
                                                defaultId: "a", avatars: [:])

        XCTAssertEqual(MasterBackup.manifest(in: combined)?.included, ["a", "b"])
        // The default's files stay where an app from before profiles looks.
        XCTAssertEqual(try ZipArchive(data: combined).data(for: "app_data.json"), Data("main".utf8))
        let other = try XCTUnwrap(MasterBackup.slice(of: combined, profile: "b"))
        XCTAssertEqual(try ZipArchive(data: other).data(for: "app_data.json"), Data("kids".utf8))
        XCTAssertNil(try MasterBackup.slice(of: combined, profile: "c"))
        XCTAssertNil(MasterBackup.manifest(in: main))
    }
}
