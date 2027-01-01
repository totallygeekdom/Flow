import AppKit
import ImageIO
import SwiftUI

/// A comment writer's picture. `AsyncImage` loads again every time a row comes back on screen,
/// which made scrolling comments stutter, so these are decoded once, off the main thread, at
/// the size they're drawn, and kept.
struct CommentAvatar: View {
    let url: URL?

    private static let cache = NSCache<NSURL, NSImage>()
    private static let size: CGFloat = 32

    @State private var loaded: (url: URL, image: NSImage)?

    private var image: NSImage? {
        guard let url else { return nil }
        if let loaded, loaded.url == url { return loaded.image }
        return Self.cache.object(forKey: url as NSURL)
    }

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Circle().fill(.quaternary)
            }
        }
        .frame(width: Self.size, height: Self.size)
        .clipShape(Circle())
        .task(id: url) {
            guard let url, Self.cache.object(forKey: url as NSURL) == nil,
                  let (data, _) = try? await URLSession.shared.data(from: url) else { return }
            // Twice the drawn size, for a Retina screen.
            let pixels = Int(Self.size * 2)
            let decoded = await Task.detached(priority: .userInitiated) {
                Self.decode(data, pixels: pixels)
            }.value
            guard let decoded else { return }
            let image = NSImage(cgImage: decoded, size: NSSize(width: Self.size, height: Self.size))
            Self.cache.setObject(image, forKey: url as NSURL)
            loaded = (url, image)
        }
    }

    private nonisolated static func decode(_ data: Data, pixels: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels,
        ] as CFDictionary)
    }
}
