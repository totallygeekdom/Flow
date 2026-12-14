import Foundation

/// Finds the "load more" token at the end of a list.
///
/// YouTube sends lists a page at a time. The last item of a page is a
/// `continuationItemRenderer` (or the newer `continuationItemViewModel`)
/// holding a token; posting that token back to the same endpoint returns
/// the next page. Same logic as `continuationToken()` in the Android app.
enum ContinuationParser {
    /// A page can hold several tokens: the channel header's "About" panel,
    /// the sort chips above a channel's grid, a second section under a
    /// playlist. The one that loads more of the list is the last item of the
    /// longest list, so pick that.
    static func token(in json: JSON) -> String? {
        var best: (length: Int, token: String)?
        visitLists(json) { items in
            // A list holding only the load-more item (the About panel) has nothing to extend.
            guard items.count > 1, let last = items.last, let token = ownToken(last), !token.isEmpty,
                  items.count > (best?.length ?? 0) else { return }
            best = (items.count, token)
        }
        return best?.token
    }

    /// The token of a list item that is itself a "load more" item.
    private static func ownToken(_ item: JSON) -> String? {
        item["continuationItemRenderer"]?["continuationEndpoint"]?["continuationCommand"]?["token"]?.string
            ?? item["continuationItemViewModel"]?["continuationCommand"]?["innertubeCommand"]?["continuationCommand"]?["token"]?.string
    }

    private static func visitLists(_ json: JSON, _ body: ([JSON]) -> Void) {
        switch json {
        case .object(let dict):
            for value in dict.values { visitLists(value, body) }
        case .array(let items):
            body(items)
            for item in items { visitLists(item, body) }
        default:
            break
        }
    }
}

/// Typeahead suggestions from YouTube's suggest service.
enum SuggestionParser {
    /// The response is JavaScript: `window.google.ac.h(["query",[["suggestion",0,[512]],...],{...}])`.
    static func suggestions(from data: Data) -> [String] {
        guard let text = String(data: data, encoding: .utf8),
              let start = text.firstIndex(of: "("), let end = text.lastIndex(of: ")"), start < end,
              let json = try? JSON(data: Data(text[text.index(after: start)..<end].utf8)) else { return [] }
        return json[1]?.array.compactMap { $0[0]?.string } ?? []
    }
}
