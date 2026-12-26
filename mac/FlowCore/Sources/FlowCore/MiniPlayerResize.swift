import Foundation

/// The mini player's sizes, and what a dragged edge or corner makes of them. Kept apart from the
/// window so it can be tested.
///
/// As Apple Music's MiniPlayer: one height runs from the small player through the artwork to the
/// queue or transcript under it, and only a side edge or a corner changes the width.
public enum MiniPlayerResize {
    /// One width for both layouts, from Apple Music's narrowest up.
    public static let minWidth: CGFloat = 320
    public static let maxWidth: CGFloat = 960
    public static let smallHeight: CGFloat = 154
    /// How far a corner has to move sideways, while also moving up or down, to change the width.
    public static let sidewaysSlack: CGFloat = 8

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

        /// The whole window's.
        public var height: CGFloat { MiniPlayerResize.playerHeight(at: progress, width: width) + drawer }
    }

    /// The player part of the window, part way between small (0) and artwork (1).
    public static func playerHeight(at progress: CGFloat, width: CGFloat) -> CGFloat {
        smallHeight + (width * 9 / 16 - smallHeight) * progress
    }

    public static func clamped(_ width: CGFloat) -> CGFloat { min(max(width, minWidth), maxWidth) }

    /// `proposed` is the size AppKit would give the window, measured from where the drag began.
    public static func dragged(from start: Start, to proposed: CGSize) -> Outcome {
        let across = proposed.width - start.size.width
        let down = proposed.height - start.size.height
        // A side edge moves only across. With up or down in it, a small drift sideways is noise.
        let sideways = abs(across) >= 0.5 && (abs(down) < 0.5 || abs(across) >= sidewaysSlack)
        var result = Outcome(width: sideways ? clamped(start.size.width + across) : start.size.width,
                             progress: start.progress, drawer: start.drawer)
        if start.drawer > 0, sideways || start.progress < 0.5 {
            // Something open under a small player, or a corner: the drawer takes the height.
            result.drawer = max(start.drawer + down, 0)
        } else if start.progress > 0.5, sideways {
            // A side or corner of the artwork: it stays 16:9, the height following the width.
            result.progress = 1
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
