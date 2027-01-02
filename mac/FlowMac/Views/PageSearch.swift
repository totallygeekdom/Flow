import AppKit
import SwiftUI

/// The title bar field itself, for a page that hangs something from it.
final class SearchFieldReference {
    weak var field: NSSearchField?
}

extension View {
    /// A page's search field in the title bar. `.searchable` can't be used under `PageStack`: the
    /// window would collect one from every page that's alive, and it can't be taken back without
    /// rebuilding the page. Setting `isFocused` puts the keyboard in the field (⌘F).
    func pageSearch(text: Binding<String>, prompt: String, isFocused: Binding<Bool> = .constant(false),
                    shows: Bool = true, reference: SearchFieldReference? = nil,
                    onSubmit: @escaping () -> Void = {}) -> some View {
        pageToolbar {
            if shows {
                ToolbarItem(placement: .primaryAction) {
                    PageSearchField(text: text, prompt: prompt, isFocused: isFocused, reference: reference,
                                    onSubmit: onSubmit)
                        // One compact width, focused or not; narrower in a small window.
                        .frame(minWidth: 140, idealWidth: 200, maxWidth: 200)
                }
            }
        }
    }
}

/// The system's search field, with its own magnifying glass, clear button and Esc.
private struct PageSearchField: NSViewRepresentable {
    @Binding var text: String
    let prompt: String
    @Binding var isFocused: Bool
    var reference: SearchFieldReference?
    let onSubmit: () -> Void

    final class Field: NSSearchField {
        var onFocus: () -> Void = {}

        override func becomeFirstResponder() -> Bool {
            let became = super.becomeFirstResponder()
            if became { onFocus() }
            return became
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: PageSearchField
        var wasFocused = false

        init(_ parent: PageSearchField) { self.parent = parent }

        /// Typing, and the clear button.
        @objc func changed(_ field: NSSearchField) {
            if parent.text != field.stringValue { parent.text = field.stringValue }
        }

        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSSearchField { changed(field) }
        }

        func controlTextDidEndEditing(_ note: Notification) {
            parent.isFocused = false
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            guard command == #selector(NSResponder.insertNewline(_:)) else { return false }
            parent.onSubmit()
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        reference?.field = field
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.changed(_:))
        field.sendsSearchStringImmediately = true
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        reference?.field = field
        field.placeholderString = prompt
        field.setAccessibilityLabel(prompt)
        field.onFocus = { [weak coordinator] in
            // After this update, as it can be one that moved the keyboard.
            DispatchQueue.main.async { coordinator?.parent.isFocused = true }
        }
        if field.stringValue != text { field.stringValue = text }
        let wanted = isFocused
        let wasFocused = coordinator.wasFocused
        coordinator.wasFocused = wanted
        DispatchQueue.main.async {
            guard let window = field.window else { return }
            if wanted, field.currentEditor() == nil {
                window.makeFirstResponder(field)
            } else if !wanted, wasFocused, field.currentEditor() != nil {
                window.makeFirstResponder(nil)
            }
        }
    }
}
