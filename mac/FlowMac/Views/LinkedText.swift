import SwiftUI
import FlowCore

/// Text with its links and timestamps made clickable, like Flow's descriptions and comments on
/// Android: a web address opens in your browser, and "1:23" jumps the playing video to 1:23.
struct LinkedText: View {
    let text: String
    /// Custom emoji that stand in for parts of `text`.
    var emojis: [CommentEmoji] = []
    /// The words of a comment search, marked where they are found.
    var finds: [String] = []

    @Environment(PlayerController.self) private var controller

    private var marked: AttributedString {
        var result = Self.attributed(text)
        guard !finds.isEmpty else { return result }
        for found in SharedEngine.commentFinds(text, terms: finds) {
            let lower = String.Index(utf16Offset: found.lowerBound, in: text)
            let upper = String.Index(utf16Offset: found.upperBound, in: text)
            guard let start = AttributedString.Index(lower, within: result),
                  let end = AttributedString.Index(upper, within: result) else { continue }
            result[start..<end].backgroundColor = Color.accentColor.opacity(0.35)
        }
        return result
    }

    var body: some View {
        Self.text(marked, of: text, emojis: emojis)
            .selectableText()
            .onAppear { Self.load(emojis) }
            .onChange(of: emojis) { Self.load(emojis) }
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == Self.seekScheme, let seconds = Double(url.host() ?? "") else { return .systemAction }
                controller.seek(to: seconds)
                return .handled
            })
    }

    static let seekScheme = "flow-seek"
    private static let emojiHeight: CGFloat = 18

    static func load(_ emojis: [CommentEmoji]) {
        InlineImages.shared.load(emojis.map(\.url), height: emojiHeight)
    }

    /// `linked`, which is `text` with its links, with each emoji's code replaced by its picture.
    /// YouTube counts the positions in UTF-16.
    static func text(_ linked: AttributedString, of text: String, emojis: [CommentEmoji]) -> Text {
        guard !emojis.isEmpty else { return Text(linked) }
        var result = Text(verbatim: "")
        var done = linked.startIndex
        for emoji in emojis.sorted(by: { $0.start < $1.start }) {
            guard emoji.start >= 0, emoji.length > 0, emoji.start + emoji.length <= text.utf16.count else { continue }
            let from = String.Index(utf16Offset: emoji.start, in: text)
            let to = String.Index(utf16Offset: emoji.start + emoji.length, in: text)
            guard let lower = AttributedString.Index(from, within: linked),
                  let upper = AttributedString.Index(to, within: linked), lower >= done else { continue }
            result = result + Text(AttributedString(linked[done..<lower]))
                + InlineImages.shared.text(emoji.url, height: emojiHeight, fallback: String(text[from..<to]))
            done = upper
        }
        return result + Text(AttributedString(linked[done...]))
    }

    private final class Linked {
        let value: AttributedString
        init(_ value: AttributedString) { self.value = value }
    }

    /// Kept, because a page asks again on every redraw, such as each step of a window resize.
    private static let cache = NSCache<NSString, Linked>()

    /// `text` with web addresses linked, and timestamps linked to `flow-seek://<seconds>`.
    static func attributed(_ text: String) -> AttributedString {
        if let kept = cache.object(forKey: text as NSString) { return kept.value }
        var result = AttributedString(text)

        func link(_ range: Range<String.Index>, to url: URL) {
            guard let lower = AttributedString.Index(range.lowerBound, within: result),
                  let upper = AttributedString.Index(range.upperBound, within: result) else { return }
            result[lower..<upper].link = url
        }

        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let whole = NSRange(text.startIndex..., in: text)
            for match in detector.matches(in: text, range: whole) {
                if let range = Range(match.range, in: text), let url = match.url { link(range, to: url) }
            }
        }

        for match in text.matches(of: #/(?:(\d{1,2}):)?(\d{1,2}):(\d{2})/#) {
            let range = match.range
            // Skip pieces of longer numbers like "12:34:56:78" or "3.14:15".
            if range.lowerBound > text.startIndex {
                let before = text[text.index(before: range.lowerBound)]
                if before.isNumber || before == ":" { continue }
            }
            if range.upperBound < text.endIndex {
                let after = text[range.upperBound]
                if after.isNumber || after == ":" { continue }
            }
            let hours = Int(match.output.1 ?? "0") ?? 0
            let minutes = Int(match.output.2) ?? 0
            let seconds = Int(match.output.3) ?? 0
            guard seconds < 60, let url = URL(string: "\(seekScheme)://\(hours * 3600 + minutes * 60 + seconds)") else { continue }
            link(range, to: url)
        }
        cache.setObject(Linked(result), forKey: text as NSString)
        return result
    }
}
