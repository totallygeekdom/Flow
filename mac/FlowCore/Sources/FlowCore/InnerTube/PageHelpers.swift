import Foundation

/// Small helpers for reading YouTube's answers.
enum PageHelpers {
    static func unique<T: Identifiable>(_ items: [T]) -> [T] {
        var seen = Set<T.ID>()
        return items.filter { seen.insert($0.id).inserted }
    }

    static func bestThumbnail(_ json: JSON?) -> URL? {
        let thumbnails = json?["thumbnails"]?.array ?? []
        let best = thumbnails.max { ($0["width"]?.int ?? 0) < ($1["width"]?.int ?? 0) }
        guard var string = best?["url"]?.string else { return nil }
        if string.hasPrefix("//") { string = "https:" + string }
        return URL(string: string)
    }
}
