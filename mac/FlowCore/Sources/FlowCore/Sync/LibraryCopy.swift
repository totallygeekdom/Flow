import Foundation

/// The copy of the library kept from before linking, in "Before Sync" beside the library.
public enum LibraryCopy {
    /// Saves `library` to "Before Sync/<seconds>/library.json" in `folder` and returns that file.
    @discardableResult
    public static func beforeSync(_ library: LibraryData, in folder: URL, at date: Date = Date()) throws -> URL {
        let copy = JSONFileStore<LibraryData>(
            filename: "library.json",
            directory: folder.appendingPathComponent("Before Sync/\(Int(date.timeIntervalSince1970))", isDirectory: true))
        try copy.save(library)
        return copy.url
    }
}
