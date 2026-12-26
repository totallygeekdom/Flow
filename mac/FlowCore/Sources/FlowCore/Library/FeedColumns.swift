/// Android's "Cards per row" (`home_feed_columns`).
public enum FeedColumns: String, CaseIterable, Sendable {
    case auto = "AUTO", one = "ONE", two = "TWO", three = "THREE"

    public var fixedCount: Int? {
        switch self {
        case .auto: nil
        case .one: 1
        case .two: 2
        case .three: 3
        }
    }

    /// How many cards go in a row `width` points wide, as Flow's `FeedGridLayout` decides it on a
    /// tablet: cards at least 272 wide, three at most unless that would stretch them past 460.
    public func count(width: Double) -> Int {
        if let fixedCount { return fixedCount }
        let fitting = max(1, Int(width / 272))
        var columns = min(fitting, 3)
        while columns < fitting, width / Double(columns) > 460 { columns += 1 }
        return columns
    }
}
