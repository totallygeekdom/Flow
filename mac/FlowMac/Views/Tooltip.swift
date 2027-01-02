import SwiftUI

extension View {
    /// `.help`, silent on a page with a video over it. AppKit shows a view's tooltip whatever is
    /// drawn on top of it, so use this and not `.help`.
    func hoverHelp(_ text: String) -> some View { modifier(HoverHelp(text: text)) }

    /// Names a control that shows only an icon: the label is the tooltip you see when the pointer
    /// rests on it, and what VoiceOver reads. `shortcut` is added to the tooltip, like "Pause (⌘P)".
    ///
    /// Helpers that build icon-only buttons should take a label with no default value and pass it
    /// here, so the compiler catches a button without one.
    func tooltip(_ label: String, shortcut: String? = nil) -> some View {
        hoverHelp(shortcut.map { "\(label) (\($0))" } ?? label)
            .accessibilityLabel(label)
    }
}

/// A button that shows only an icon. It can't be made without a label.
struct IconButton: View {
    let label: String
    let systemImage: String
    var shortcut: String?
    let action: () -> Void

    init(_ label: String, systemImage: String, shortcut: String? = nil, action: @escaping () -> Void) {
        self.label = label
        self.systemImage = systemImage
        self.shortcut = shortcut
        self.action = action
    }

    var body: some View {
        Button(action: action) { Image(systemName: systemImage).symbolSwap(systemImage) }
            .tooltip(label, shortcut: shortcut)
    }
}

/// An `IconButton` for the title bar. The toolbar takes its label from here when you choose
/// "Icon and Text" or "Text Only"; a bare picture has none, and shows nothing in Text Only.
struct ToolbarIconButton: View {
    let label: String
    let systemImage: String
    var shortcut: String?
    let action: () -> Void

    init(_ label: String, systemImage: String, shortcut: String? = nil, action: @escaping () -> Void) {
        self.label = label
        self.systemImage = systemImage
        self.shortcut = shortcut
        self.action = action
    }

    var body: some View {
        Button(action: action) { Label(label, systemImage: systemImage) }
            .tooltip(label, shortcut: shortcut)
    }
}

private struct HoverHelp: ViewModifier {
    @Environment(\.isPageHidden) private var isPageHidden
    let text: String

    func body(content: Content) -> some View {
        content.help(isPageHidden ? "" : text)
    }
}
