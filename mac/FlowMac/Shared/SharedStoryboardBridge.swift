import CoreGraphics
import Foundation
import FlowShared

/// Android's storyboard reading (SharedStoryboard) in Swift types.
struct Storyboard {
    private let shared: SharedStoryboard

    init?(spec: String, duration: Double) {
        let storyboard = SharedStoryboard(spec: spec, durationMs: Int64(duration * 1000))
        if storyboard.isEmpty { return nil }
        shared = storyboard
    }

    func frame(at seconds: Double, targetWidth: Int) -> StoryTile? {
        shared.frame(positionMs: Int64(seconds * 1000), targetWidth: Int32(targetWidth)).map(Self.tile)
    }

    /// The filmstrip's pictures and where each starts, with `seconds` under `thumbX`.
    func strip(at seconds: Double, thumbX: Double, size: CGSize) -> [(left: Double, tile: StoryTile)] {
        shared.strip(positionMs: Int64(seconds * 1000), thumbX: thumbX,
                     width: size.width, height: size.height, targetWidth: 224)
            .map { ($0.left, Self.tile($0.tile)) }
    }

    private static func tile(_ t: SharedStoryTile) -> StoryTile {
        StoryTile(sheet: t.sheetUrl, rect: CGRect(x: Int(t.left), y: Int(t.top), width: Int(t.width), height: Int(t.height)))
    }
}
