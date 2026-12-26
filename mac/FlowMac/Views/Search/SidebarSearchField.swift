import AppKit
import SwiftUI

/// The app's search field, at the top of the sidebar as in Apple Music and the App Store. Using it
/// shows Search, where your recent searches and YouTube's suggestions are; Return runs the search.
/// Its own view, so typing redraws this and the Search page, not the whole window.
struct SidebarSearchField: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        NativeSearchField(
            text: appState.searchText,
            focusRequest: appState.searchFocusRequest,
            changed: { text in
                appState.searchText = text
                appState.openSearch()
            },
            clicked: { appState.openSearch() },
            submit: { text in
                appState.openSearch()
                appState.pendingSearch = text
            }
        )
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }
}

/// The system's own search field. SwiftUI's `.searchable` belongs to a page, and several pages
/// already have one for filtering, so the sidebar's is made directly.
private struct NativeSearchField: NSViewRepresentable {
    let text: String
    /// Goes up each time something asks for the cursor to be put here.
    let focusRequest: Int
    let changed: (String) -> Void
    let clicked: () -> Void
    let submit: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.placeholderString = "Search YouTube"
        field.controlSize = .large
        field.sendsWholeSearchString = true
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setAccessibilityLabel("Search YouTube")
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        field.clicked = clicked
        if field.stringValue != text { field.stringValue = text }
        if field.focusRequest != focusRequest {
            field.focusRequest = focusRequest
            field.focus()
        }
    }

    final class Field: NSSearchField {
        var clicked: (() -> Void)?
        var focusRequest = 0

        override func mouseDown(with event: NSEvent) {
            clicked?()
            super.mouseDown(with: event)
        }

        /// Tried twice: a sidebar that is still sliding back in can't take the cursor yet.
        func focus() {
            for delay in [0.05, 0.4] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, currentEditor() == nil else { return }
                    window?.makeFirstResponder(self)
                }
            }
        }

        /// A new window hands the cursor to its first field, which would take the player's keys.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard let self, focusRequest == 0, currentEditor() != nil else { return }
                window?.makeFirstResponder(nil)
            }
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: NativeSearchField

        init(_ parent: NativeSearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            parent.changed(field.stringValue)
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            parent.submit(control.stringValue)
            // Out of the field, so Space and the arrows work on the player again.
            control.window?.makeFirstResponder(nil)
            return true
        }
    }
}
