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
