import Foundation

/// Saves a `Codable` value as a JSON file in the app's Application Support folder.
///
/// The Mac app is sandboxed, so this lands in
/// ~/Library/Containers/io.github.aedev.flow.mac/Data/Library/Application Support/Flow/.
public struct JSONFileStore<Value: Codable>: Sendable {
    public let url: URL

    public init(filename: String, directory: URL? = nil) {
        let base = directory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow", isDirectory: true)
        self.url = base.appendingPathComponent(filename)
    }

    /// Returns nil if the file doesn't exist yet or can't be read. A file that's there but
    /// can't be decoded is moved aside, so the next save doesn't overwrite what was in it.
    public func load() -> Value? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        do {
            return try Self.decoder.decode(Value.self, from: data)
        } catch {
            let stamp = Int(Date().timeIntervalSince1970)
            let aside = url.deletingLastPathComponent()
                .appendingPathComponent("\(url.lastPathComponent).unreadable-\(stamp)")
            try? FileManager.default.moveItem(at: url, to: aside)
            return nil
        }
    }

    public func save(_ value: Value) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // `.atomic` writes to a temporary file first, so a crash never leaves half a file.
        try Self.encoder.encode(value).write(to: url, options: .atomic)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
