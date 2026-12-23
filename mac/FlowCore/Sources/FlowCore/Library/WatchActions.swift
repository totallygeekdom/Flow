/// A button under a video, ported from Android's `WatchAction`. Settings store the raw values,
/// so a case is never renamed. Android's Background button (the Mac already keeps playing) and
/// Report AI (needs the AI channel lists, not ported yet) are not here.
public enum WatchAction: String, CaseIterable, Sendable, Identifiable {
    case likeDislike = "LIKE_DISLIKE"
    case save = "SAVE"
    case download = "DOWNLOAD"
    case note = "NOTE"
    case background = "BACKGROUND"
    case share = "SHARE"
    case copyLink = "COPY_LINK"
    case copyAtTime = "COPY_AT_TIME"
    case watched = "WATCHED"

    public var id: String { rawValue }

    /// The cases are declared in Android's default order.
    public static let defaultOrder = allCases

    /// Every button in the saved order; one the saved order has never seen joins after the
    /// button it follows by default.
    public static func ordered(_ saved: String) -> [WatchAction] {
        guard !saved.isEmpty else { return defaultOrder }
        var order: [WatchAction] = []
        for name in saved.split(separator: ",") {
            if let action = WatchAction(rawValue: String(name)), !order.contains(action) { order.append(action) }
        }
        for (index, action) in defaultOrder.enumerated() where !order.contains(action) {
            let predecessor = defaultOrder[..<index].last { order.contains($0) }
            order.insert(action, at: predecessor.flatMap { order.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        }
        return order
    }

    public static func serialize(_ actions: [WatchAction]) -> String {
        actions.map(\.rawValue).joined(separator: ",")
    }

    /// The buttons one video shows. `combineShare` folds both copy buttons into Share.
    public static func row(order: String, hidden: String, combineShare: Bool, notes: Bool, markWatched: Bool) -> [WatchAction] {
        let hiddenNames = Set(hidden.split(separator: ",").map(String.init))
        return ordered(order).filter { action in
            if hiddenNames.contains(action.rawValue) { return false }
            switch action {
            case .copyLink, .copyAtTime: return !combineShare
            case .note: return notes
            case .watched: return markWatched
            default: return true
            }
        }
    }
}
