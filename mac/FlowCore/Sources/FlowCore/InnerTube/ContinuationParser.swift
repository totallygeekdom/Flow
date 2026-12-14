import Foundation

/// Finds the "load more" token at the end of a list.
///
/// YouTube sends lists a page at a time. The last item of a page is a
/// `continuationItemRenderer` (or the newer `continuationItemViewModel`)
/// holding a token; posting that token back to the same endpoint returns
/// the next page. Same logic as `continuationToken()` in the Android app.
enum ContinuationParser {
    static func token(in json: JSON) -> String? {
        let renderers = json.all("continuationItemRenderer").compactMap {
            $0["continuationEndpoint"]?["continuationCommand"]?["token"]?.string
        }
        let viewModels = json.all("continuationItemViewModel").compactMap {
            $0["continuationCommand"]?["innertubeCommand"]?["continuationCommand"]?["token"]?.string
        }
        return (renderers + viewModels).last { !$0.isEmpty }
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
