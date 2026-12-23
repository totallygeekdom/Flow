import SwiftUI

extension View {
    /// Names a control that shows only an icon: the label is the tooltip you see when the pointer
    /// rests on it, and what VoiceOver reads. `shortcut` is added to the tooltip, like "Pause (⌘P)".
    ///
    /// Helpers that build icon-only buttons should take a label with no default value and pass it
    /// here, so the compiler catches a button without one.
    func tooltip(_ label: String, shortcut: String? = nil) -> some View {
        help(shortcut.map { "\(label) (\($0))" } ?? label)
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
        Button(action: action) { Image(systemName: systemImage) }
            .tooltip(label, shortcut: shortcut)
    }
}
