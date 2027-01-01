import Foundation

/// Writes a .zip with its files stored as they are, which any zip reader opens, Android's included.
/// (Foundation's way of zipping puts everything in a folder, and Android looks at the top level.)
public enum ZipWriter {
    public static func archive(_ files: [(name: String, data: Data)]) -> Data {
        var archive = Data()
        var directory = Data()
        for file in files {
            let name = Data(file.name.utf8)
            let offset = UInt32(archive.count)
            // Version needed, flags (names are UTF-8), method (stored), time, date (1 January 1980),
            // checksum, both sizes, name length, extra length.
            var shared = Data()
            for value: UInt16 in [20, 0x0800, 0, 0, 0x21] { shared.append(little: value) }
            shared.append(little: crc32(file.data))
            shared.append(little: UInt32(file.data.count))
            shared.append(little: UInt32(file.data.count))
            shared.append(little: UInt16(name.count))
            shared.append(little: UInt16(0))

            archive.append(little: UInt32(0x0403_4b50))
            archive.append(shared)
            archive.append(name)
            archive.append(file.data)

            directory.append(little: UInt32(0x0201_4b50))
            directory.append(little: UInt16(20))
            directory.append(shared)
            // Comment length, disk number, internal and external attributes.
            for value: UInt16 in [0, 0, 0, 0, 0] { directory.append(little: value) }
            directory.append(little: offset)
            directory.append(name)
        }
        let start = UInt32(archive.count)
        archive.append(directory)
        archive.append(little: UInt32(0x0605_4b50))
        for value: UInt16 in [0, 0, UInt16(files.count), UInt16(files.count)] { archive.append(little: value) }
        archive.append(little: UInt32(directory.count))
        archive.append(little: start)
        archive.append(little: UInt16(0))
        return archive
    }

    private static let table: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { value, _ in value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
    }

    static func crc32(_ data: Data) -> UInt32 {
        ~data.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }
}

private extension Data {
    mutating func append<Number: FixedWidthInteger>(little value: Number) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
