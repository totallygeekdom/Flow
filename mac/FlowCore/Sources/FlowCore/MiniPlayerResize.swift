import Foundation
#if canImport(CoreGraphics)
// `CGRect`'s edges come from here on the Mac; on Linux they're in Foundation.
import CoreGraphics
#endif

/// The mini player's sizes, and what a dragged edge or corner makes of them. Kept apart from the
/// window so it can be tested.
///
/// As Apple Music's MiniPlayer: one height runs from the small player through the artwork to the
/// queue or transcript under it, and only a side edge or a corner changes the width. The window is
/// never shorter than the artwork needs: widening uses up what's under the artwork and then grows
/// the window, and narrowing keeps the height, the queue or transcript taking what's freed.
public enum MiniPlayerResize {
    /// One width for both layouts, from Apple Music's narrowest up.
    public static let minWidth: CGFloat = 320
    public static let maxWidth: CGFloat = 960
    public static let smallHeight: CGFloat = 154
    /// How far a corner has to move sideways, while also moving up or down, to change the width.
    public static let sidewaysSlack: CGFloat = 8
    /// Less of a drawer than this, left when the edge is let go, closes it.
    public static let minDrawer: CGFloat = 80
    /// How far from small to the artwork an edge has to be left for the artwork to stay.
    public static let artworkThreshold: CGFloat = 0.35

    /// What can be under the player.
    public enum Drawer: String {
        case queue, transcript
    }

    /// The window as it was when the drag began. `drawer` is 0 when nothing is open.
    public struct Start {
        public var size: CGSize
        /// 0 small, 1 artwork.
        public var progress: CGFloat
        public var drawer: CGFloat
        public var hasDrawer: Bool

        public init(size: CGSize, progress: CGFloat, drawer: CGFloat, hasDrawer: Bool) {
            (self.size, self.progress, self.drawer, self.hasDrawer) = (size, progress, drawer, hasDrawer)
        }
    }

    public struct Outcome: Equatable {
        public var width: CGFloat
        public var progress: CGFloat
        public var drawer: CGFloat

        public init(width: CGFloat, progress: CGFloat, drawer: CGFloat) {
            (self.width, self.progress, self.drawer) = (width, progress, drawer)
        }

        /// The whole window's.
        public var height: CGFloat { MiniPlayerResize.playerHeight(at: progress, width: width) + drawer }
    }

    /// The player part of the window, part way between small (0) and artwork (1).
    public static func playerHeight(at progress: CGFloat, width: CGFloat) -> CGFloat {
        smallHeight + (width * 9 / 16 - smallHeight) * progress
    }

    public static func clamped(_ width: CGFloat) -> CGFloat { min(max(width, minWidth), maxWidth) }

    /// What pulling the edge down past the artwork opens: the one used last, or the other when
    /// this video hasn't got that one.
    public static func drawerToPull(last: Drawer, hasQueue: Bool, hasTranscript: Bool) -> Drawer? {
        switch last {
        case .queue: hasQueue ? .queue : hasTranscript ? .transcript : nil
        case .transcript: hasTranscript ? .transcript : hasQueue ? .queue : nil
        }
    }

    /// Where the window settles from where the edge was let go.
    public static func released(_ outcome: Outcome, hasDrawer: Bool) -> Outcome {
        var result = outcome
        result.progress = outcome.progress > artworkThreshold ? 1 : 0
        if hasDrawer, outcome.drawer < minDrawer { result.drawer = 0 }
        return result
    }

    /// Where the top goes (y upwards, as AppKit's) when a side edge makes the window taller: it
    /// grows as much up as down, as Apple Music's, and stays on the screen.
    public static func top(growing start: CGRect, to height: CGFloat, on screen: CGRect) -> CGFloat {
        guard height > start.height else { return start.maxY }
        let centred = start.maxY + (height - start.height) / 2
        // The top last: the window's buttons have to stay reachable.
        return min(max(centred, screen.minY + height), screen.maxY)
    }

    /// `proposed` is the size AppKit would give the window, measured from where the drag began.
    public static func dragged(from start: Start, to proposed: CGSize) -> Outcome {
        let across = proposed.width - start.size.width
        let down = proposed.height - start.size.height
        // A side edge moves only across. With up or down in it, a small drift sideways is noise.
        let sideways = abs(across) >= 0.5 && (abs(down) < 0.5 || abs(across) >= sidewaysSlack)
        var result = Outcome(width: sideways ? clamped(start.size.width + across) : start.size.width,
                             progress: start.progress, drawer: start.drawer)
        if start.drawer > 0, start.progress < 0.5 {
            // Something open under a small player: the drawer takes the height.
            result.drawer = max(start.drawer + down, 0)
        } else if start.progress > 0.5, sideways {
            // A side or corner of the artwork: it stays 16:9. The height is the edge's, or the
            // artwork's when that's more, and the drawer takes what the artwork leaves.
            let total = playerHeight(at: start.progress, width: start.size.width) + start.drawer + down
            result.progress = 1
            result.drawer = start.hasDrawer ? max(total - result.width * 9 / 16, 0) : 0
        } else {
            // The top or bottom edge: the drawer goes first on the way up and comes last on the
            // way down, with the artwork between it and the small player. With nothing under it,
            // the window stops at the artwork's full height.
            let total = playerHeight(at: start.progress, width: start.size.width) + start.drawer + down
            let artwork = result.width * 9 / 16
            result.drawer = 0
            if total > artwork {
                result.progress = 1
                if start.hasDrawer { result.drawer = total - artwork }
            } else {
                result.progress = min(max((total - smallHeight) / (artwork - smallHeight), 0), 1)
            }
        }
        return result
    }
}
