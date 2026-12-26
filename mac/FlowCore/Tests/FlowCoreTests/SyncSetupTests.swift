import XCTest
@testable import FlowCore
#if canImport(CoreImage)
import CoreImage
#endif

/// The parts of linking a Mac that need no screen and no phone.
final class SyncSetupTests: XCTestCase {
    func testTheCopyBeforeLinkingHoldsTheWholeLibrary() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var library = LibraryData()
        library.toggleLike(Video(id: "v1", title: "A", channelName: "C"))
        let first = try LibraryCopy.beforeSync(library, in: folder, at: Date(timeIntervalSince1970: 100))
        XCTAssertEqual(first.path, folder.appendingPathComponent("Before Sync/100/library.json").path)
        let read = JSONFileStore<LibraryData>(filename: "library.json", directory: first.deletingLastPathComponent()).load()
        XCTAssertEqual(read?.liked.map(\.id), ["v1"])
        // Linking again keeps the earlier copy.
        try LibraryCopy.beforeSync(LibraryData(), in: folder, at: Date(timeIntervalSince1970: 200))
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
    }

    #if canImport(Security)
    func testKeysAreKeptReplacedAndDeleted() throws {
        // A name of its own, so the app's real keys are never touched.
        let store = SyncKeyStore(service: "io.github.aedev.flow.mac.sync.test-\(UUID().uuidString)")
        defer { store.delete() }
        XCTAssertNil(try store.read())
        try store.write("first")
        XCTAssertEqual(try store.read(), "first")
        try store.write("second")
        XCTAssertEqual(try store.read(), "second")
        store.delete()
        XCTAssertNil(try store.read())
    }
    #endif

    #if canImport(CoreImage)
    func testTheQRCodeReadsBackAsThePairingCode() throws {
        // The shape and size of a real code, with the curly apostrophe macOS puts in computer names.
        let code = #"{"c":"q83vEjRWeJCrze8SNFZ4kKvN7xI0VniQq83vEjRWeJA","d":"Sam’s MacBook Air","#
            + #""l":[{"h":"192.168.1.23","p":54321},{"h":"10.0.0.7","p":54321}],"r":"n","t":"q83vEjRWeJCrze8SNFZ4kA","v":2}"#
        let image = try XCTUnwrap(PairingQR.image(for: code))
        // As on screen: several pixels to a square, inside a white margin.
        let large = CIImage(cgImage: image).samplingNearest().transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let page = large.composited(over: CIImage(color: .white).cropped(to: large.extent.insetBy(dx: -48, dy: -48)))
        let detector = try XCTUnwrap(CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: nil))
        let found = detector.features(in: page).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        XCTAssertEqual(found, [code])
    }
    #endif
}
