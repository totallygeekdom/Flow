import AppKit

/// The mini player's window. In a file of its own so `scripts/panel-check` can build it alone.
final class MiniPlayerPanel: NSWindow {
    var onClose: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    var place: ((NSRect) -> NSRect)?

    /// Size and position change together, so the window never shows in the wrong place first.
    ///
    /// `dynamic` matters: `animator()` returns AppKit's stand-in, which Swift takes to be this
    /// class. Without it an optimised build runs this body on the stand-in, reads `place` from
    /// memory that isn't there, and crashes.
    @objc dynamic override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(place?(frameRect) ?? frameRect, display: flag)
    }

    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}
