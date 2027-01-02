import AppKit
import Observation
import SwiftUI

/// Pictures that sit in a line of text: custom emoji and member badges, in chat and comments.
///
/// One cache for the app, and its downloads belong to no view. A download tied to a row was
/// cancelled when the row scrolled away, and rows that were waiting for the same emoji then went on
/// showing its code.
@MainActor @Observable
final class InlineImages {
    static let shared = InlineImages()

    private struct Key: Hashable {
        let url: URL
        let height: CGFloat
    }

    private var images: [Key: NSImage] = [:]
    private var failed: Set<Key> = []
    @ObservationIgnored private var asked: Set<Key> = []

    /// A failed picture is asked for again by the next row that has it.
    func load(_ urls: [URL], height: CGFloat) {
        for url in urls {
            let key = Key(url: url, height: height)
            guard asked.insert(key).inserted else { continue }
            Task {
                if let data = try? await URLSession.shared.data(from: url).0, let image = NSImage(data: data),
                   image.size.height > 0 {
                    image.size = NSSize(width: height * image.size.width / image.size.height, height: height)
                    images[key] = image
                    failed.remove(key)
                } else {
                    failed.insert(key)
                    asked.remove(key)
                }
            }
        }
    }

    /// The picture as a piece of text. While it loads its space is kept, so lines don't jump; only
    /// one that can't be loaded shows `fallback`.
    func text(_ url: URL, height: CGFloat, fallback: String) -> Text {
        let key = Key(url: url, height: height)
        if images[key] == nil, failed.contains(key) { return Text(verbatim: fallback) }
        let image = images[key] ?? NSImage(size: NSSize(width: height, height: height), flipped: false) { _ in true }
        // Lowered so its middle is near the middle of the letters.
        return Text(Image(nsImage: image)).baselineOffset(-height / 4)
    }
}
