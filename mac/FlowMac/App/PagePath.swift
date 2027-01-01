import Foundation

/// The pages opened over a section's first page, in order. It stands where `NavigationPath` did,
/// for `PageStack`, which keeps them alive under each other.
struct PagePath: Equatable {
    struct Entry: Identifiable {
        let id = UUID()
        let value: AnyHashable
    }
    private(set) var entries: [Entry] = []

    var count: Int { entries.count }
    var isEmpty: Bool { entries.isEmpty }

    mutating func append<Value: Hashable>(_ value: Value) {
        entries.append(Entry(value: AnyHashable(value)))
    }

    mutating func removeLast() {
        if !entries.isEmpty { entries.removeLast() }
    }

    static func == (lhs: PagePath, rhs: PagePath) -> Bool {
        lhs.entries.map(\.id) == rhs.entries.map(\.id)
    }
}
