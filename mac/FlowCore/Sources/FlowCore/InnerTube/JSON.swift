import Foundation

/// A loosely typed JSON value.
///
/// YouTube's InnerTube responses are huge, deeply nested and change shape often.
/// Rather than mirror every renderer as a `Codable` struct (the Android app has
/// dozens), we decode into this enum and pick out only the fields we need.
public enum JSON: Decodable, Sendable, Equatable {
    case object([String: JSON])
    case array([JSON])
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSON].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSON].self))
        }
    }

    public init(data: Data) throws {
        self = try JSONDecoder().decode(JSON.self, from: data)
    }

    public subscript(key: String) -> JSON? {
        if case .object(let dict) = self { return dict[key] }
        return nil
    }

    public subscript(index: Int) -> JSON? {
        if case .array(let items) = self, items.indices.contains(index) { return items[index] }
        return nil
    }

    public var string: String? {
        switch self {
        case .string(let value): value
        case .number(let value): value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(value)) : String(value)
        default: nil
        }
    }

    /// Numbers, and numeric strings (YouTube sends many numbers as strings).
    public var int: Int? {
        switch self {
        case .number(let value): Int(value)
        case .string(let value): Int(value)
        default: nil
        }
    }

    public var bool: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    public var array: [JSON] {
        if case .array(let items) = self { return items }
        return []
    }

    /// YouTube text comes as `{"simpleText": "..."}` or `{"runs": [{"text": "..."}, ...]}`.
    public var text: String? {
        if let simple = self["simpleText"]?.string { return simple }
        let runs = self["runs"]?.array.compactMap { $0["text"]?.string } ?? []
        return runs.isEmpty ? nil : runs.joined()
    }

    /// Every value stored under `key`, at any depth, in document order.
    ///
    /// Handy for things like "every videoRenderer in this search response",
    /// without caring which shelves or sections YouTube wrapped them in today.
    public func all(_ key: String) -> [JSON] {
        var found: [JSON] = []
        collect(key, into: &found)
        return found
    }

    private func collect(_ key: String, into found: inout [JSON]) {
        switch self {
        case .object(let dict):
            // Sorted keys keep the order stable, since dictionaries are unordered.
            for (childKey, value) in dict.sorted(by: { $0.key < $1.key }) {
                if childKey == key { found.append(value) }
                value.collect(key, into: &found)
            }
        case .array(let items):
            for item in items { item.collect(key, into: &found) }
        default:
            break
        }
    }
}
