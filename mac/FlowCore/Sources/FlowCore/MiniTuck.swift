/// The mini player against the window's sides: tucked away past one, with only a tab left on screen,
/// as macOS's Picture in Picture does. Positions are of the picture's centre, across the space.
public enum MiniTuck {
    public enum Side: Sendable { case left, right }

    /// How much of the picture is past a side, from 0 (all on screen) to 1 (all off it).
    public static func offFraction(x: Double, width: Double, container: Double) -> Double {
        guard width > 0 else { return 0 }
        let over = max(width / 2 - x, x + width / 2 - container, 0)
        return min(over / width, 1)
    }

    /// How near a side the pointer comes before a dragged picture starts to hide, in points.
    /// Measured by eye from a recording of macOS's Picture in Picture.
    public static let reach = 24.0

    /// The side the pointer is nearer, and how far that hides a dragged picture: 0 at `reach` from
    /// the side or further in, 1 at the side or past it.
    public static func pointer(x: Double, container: Double) -> (side: Side, fraction: Double) {
        let side: Side = x < container / 2 ? .left : .right
        let distance = side == .left ? x : container - x
        return (side, min(max((reach - distance) / reach, 0), 1))
    }

    /// Let go this far hidden, a dragged picture tucks away.
    public static func tucks(_ fraction: Double) -> Bool { fraction >= 0.5 }

    /// A tucked picture dragged by the pointer and let go clear of the side: out if it went inwards.
    public static func dragsOut(_ side: Side, translation: Double, velocity: Double) -> Bool {
        let inwards = side == .left ? 1.0 : -1.0
        return translation * inwards > 8 || velocity * inwards > 900
    }

    /// Where a tucked picture rests: just past its side.
    public static func restX(_ side: Side, width: Double, container: Double) -> Double {
        side == .left ? -width / 2 : container + width / 2
    }

    /// Let go of a tucked picture: it comes out if it was pulled or flicked inwards enough.
    public static func pullsOut(_ side: Side, translation: Double, velocity: Double, width: Double) -> Bool {
        let inwards = side == .left ? 1.0 : -1.0
        return translation * inwards > width * 0.15 || velocity * inwards > 900
    }
}
