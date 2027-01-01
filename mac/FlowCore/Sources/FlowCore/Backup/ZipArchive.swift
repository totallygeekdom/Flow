import Compression
import Foundation

/// Reads the files inside a .zip, which is all the backup import needs
/// (Foundation can't open zips by itself, and the app is sandboxed, so it can't run `unzip`).
///
/// A zip ends with a "central directory": a list of every file with its size and where
/// it starts. We find that list first, then pull out only the files we ask for.
/// Files are either stored as they are (method 0) or deflated (method 8).
public struct ZipArchive: Sendable {
    public enum ZipError: Error, Equatable, LocalizedError {
        case notAZip
        case unsupported(String)
        case corrupt(String)
        case tooLarge(String)

        public var errorDescription: String? {
            switch self {
            case .notAZip: "That file isn't a zip archive."
            case .unsupported(let what): "The zip uses something Flow can't read (\(what))."
            case .corrupt(let name): "The zip is damaged (\(name))."
            case .tooLarge(let name): "\(name) is too big to import."
            }
        }
    }

    private struct Entry: Sendable {
        var method: UInt16
        var compressedSize: Int
        var uncompressedSize: Int
        var localHeaderOffset: Int
    }

    /// The most one file may expand to, so a hostile zip can't fill memory.
    public static let maxFileSize = 256 * 1024 * 1024

    private let data: Data
    private let entries: [String: Entry]

    /// The names of the files inside, in no particular order.
    public var names: [String] { Array(entries.keys) }

    public init(data: Data) throws {
        // Indexed from zero, and never copied: a Google Takeout zip can be gigabytes.
        let data = data.startIndex == 0 ? data : Data(data)
        self.data = data
        let bytes = data
        guard let end = Self.findEndRecord(bytes) else { throw ZipError.notAZip }
        let count = Int(Self.u16(bytes, end + 10))
        let directoryOffset = Int(Self.u32(bytes, end + 16))
        if count == 0xFFFF || directoryOffset == 0xFFFF_FFFF { throw ZipError.unsupported("zip64") }

        var found: [String: Entry] = [:]
        var position = directoryOffset
        for _ in 0..<count {
            guard position >= 0, position + 46 <= bytes.count, Self.u32(bytes, position) == 0x0201_4b50 else {
                throw ZipError.corrupt("file list")
            }
            let method = Self.u16(bytes, position + 10)
            let compressed = Int(Self.u32(bytes, position + 20))
            let uncompressed = Int(Self.u32(bytes, position + 24))
            let nameLength = Int(Self.u16(bytes, position + 28))
            let extraLength = Int(Self.u16(bytes, position + 30))
            let commentLength = Int(Self.u16(bytes, position + 32))
            let localOffset = Int(Self.u32(bytes, position + 42))
            guard position + 46 + nameLength <= bytes.count else { throw ZipError.corrupt("file list") }
            let name = String(decoding: bytes[(position + 46)..<(position + 46 + nameLength)], as: UTF8.self)
            found[name] = Entry(method: method, compressedSize: compressed, uncompressedSize: uncompressed, localHeaderOffset: localOffset)
            position += 46 + nameLength + extraLength + commentLength
        }
        self.entries = found
    }

    public func contains(_ name: String) -> Bool { entries[name] != nil }

    /// The contents of `name`, or nil if the zip has no such file.
    public func data(for name: String) throws -> Data? {
        guard let entry = entries[name] else { return nil }
        guard entry.uncompressedSize <= Self.maxFileSize else { throw ZipError.tooLarge(name) }
        let bytes = data
        let header = entry.localHeaderOffset
        guard header >= 0, header + 30 <= bytes.count, Self.u32(bytes, header) == 0x0403_4b50 else {
            throw ZipError.corrupt(name)
        }
        let start = header + 30 + Int(Self.u16(bytes, header + 26)) + Int(Self.u16(bytes, header + 28))
        let stop = start + entry.compressedSize
        guard start >= 0, stop <= bytes.count else { throw ZipError.corrupt(name) }
        let stored = Data(bytes[start..<stop])

        switch entry.method {
        case 0:
            return stored
        case 8:
            if entry.uncompressedSize == 0 { return Data() }
            var output = [UInt8](repeating: 0, count: entry.uncompressedSize)
            let written = stored.withUnsafeBytes { source -> Int in
                guard let sourceBase = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return output.withUnsafeMutableBufferPointer { destination in
                    compression_decode_buffer(
                        destination.baseAddress!, destination.count,
                        sourceBase, source.count,
                        nil, COMPRESSION_ZLIB
                    )
                }
            }
            guard written == entry.uncompressedSize else { throw ZipError.corrupt(name) }
            return Data(output)
        default:
            throw ZipError.unsupported("compression method \(entry.method)")
        }
    }

    /// Looks backwards for the "end of central directory" marker (it can be followed by a comment).
    private static func findEndRecord(_ bytes: Data) -> Int? {
        guard bytes.count >= 22 else { return nil }
        var index = bytes.count - 22
        let lowest = max(0, bytes.count - 22 - 0xFFFF)
        while index >= lowest {
            if u32(bytes, index) == 0x0605_4b50 { return index }
            index -= 1
        }
        return nil
    }

    private static func u16(_ bytes: Data, _ at: Int) -> UInt16 {
        guard at >= 0, at + 2 <= bytes.count else { return 0 }
        return UInt16(bytes[at]) | (UInt16(bytes[at + 1]) << 8)
    }

    private static func u32(_ bytes: Data, _ at: Int) -> UInt32 {
        guard at >= 0, at + 4 <= bytes.count else { return 0 }
        let low = UInt32(u16(bytes, at))
        let high = UInt32(u16(bytes, at + 2))
        return low | (high << 16)
    }
}
