import XCTest
@testable import FlowCore

/// Reads the Mac app's source to make sure no setting is forgotten by the backup import.
final class BackupSettingsCoverageTests: XCTestCase {
    /// The `mac` folder, found from where this file is.
    private let mac = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// Each way the app names a `UserDefaults` key. `flag("…")` is a local helper around it.
    /// A layer's `add(animation, forKey:)` names an animation, not a setting.
    private let patterns = [#"AppStorage\(\s*"([^"]+)""#, #"(?<!add\(\w{1,40}, )forKey:\s*"([^"]+)""#, #"\bflag\("([^"]+)""#]

    private func keysInSource() throws -> [String: String] {
        var keys: [String: String] = [:]
        for folder in ["FlowMac", "FlowCore/Sources"] {
            let root = mac.appendingPathComponent(folder)
            let files = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
            for case let file as URL in files where file.pathExtension == "swift" {
                let source = try String(contentsOf: file, encoding: .utf8)
                for pattern in patterns {
                    let regex = try NSRegularExpression(pattern: pattern)
                    for match in regex.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
                        guard let range = Range(match.range(at: 1), in: source) else { continue }
                        keys[String(source[range])] = file.lastPathComponent
                    }
                }
            }
        }
        return keys
    }

    func testEveryMacSettingIsImportedOrMarkedMacOnly() throws {
        let keys = try keysInSource()
        XCTAssertNotNil(keys["sponsorBlockEnabled"], "the source scan found nothing: has the folder layout changed?")
        let known = Set(BackupSettings.macKeys).union(BackupSettings.macOnly)
        let missing = keys.filter { !known.contains($0.key) }.map { "\($0.key) (\($0.value))" }.sorted()
        XCTAssertEqual(missing, [], "Add each to BackupSettings.rules, or to macOnly if Android has no such setting")
    }

    func testEachSettingHasOneRule() {
        XCTAssertEqual(BackupSettings.macKeys.count, Set(BackupSettings.macKeys).count)
        XCTAssertTrue(BackupSettings.macOnly.isDisjoint(with: BackupSettings.macKeys))
    }

    /// A setting the whole Mac shares must be read from `UserDefaults.standard` in every profile.
    func testDeviceSettingsAreNeverReadFromTheProfile() throws {
        let root = mac.appendingPathComponent("FlowMac")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var wrong: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for line in lines {
                for key in ProfileStorage.deviceKeys where line.contains("\"\(key)\"") {
                    let sharedStorage = line.contains("AppStorage(\"\(key)\"") && !line.contains("store: .standard")
                    if sharedStorage || line.contains("UserDefaults.profile") {
                        wrong.append("\(file.lastPathComponent): \(key)")
                    }
                }
            }
        }
        // The sync page is only shown in the default profile, where both are the same.
        XCTAssertEqual(wrong.filter { !$0.hasPrefix("SyncSettings.swift") }.sorted(), [])
    }
}
