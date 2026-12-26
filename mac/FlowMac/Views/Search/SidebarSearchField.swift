import AppKit
import SwiftUI
import FlowCore

/// The app's search field, at the top of the sidebar as in Apple Music and the App Store. Recent
/// searches and YouTube's suggestions hang from it while you use it, and the page behind stays
/// until you search. Its own view, so typing redraws this and not the whole window.
struct SidebarSearchField: View {
    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library

    var body: some View {
        NativeSearchField(
            text: appState.searchText,
            focusRequest: appState.searchFocusRequest,
            changed: { appState.searchText = $0 },
            submit: { text, filter in
                appState.searchText = text
                Task { await appState.submitSearch(text, filter: filter, library: library) }
            }
        )
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        .alert(appState.search.notice ?? "",
               isPresented: Binding(get: { appState.search.notice != nil }, set: { if !$0 { appState.search.notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }
}

/// The system's own search field. SwiftUI's `.searchable` belongs to a page, and several pages
/// already have one for filtering, so the sidebar's is made directly.
private struct NativeSearchField: NSViewRepresentable {
    let text: String
    /// Goes up each time something asks for the cursor to be put here.
    let focusRequest: Int
    let changed: (String) -> Void
    let submit: (String, QueryFilter?) -> Void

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
        context.coordinator.field = field
        field.used = { [weak coordinator = context.coordinator] in coordinator?.showList() }
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        if field.focusRequest != focusRequest {
            field.focusRequest = focusRequest
            field.focus()
        }
    }

    static func dismantleNSView(_ field: Field, coordinator: Coordinator) {
        coordinator.list.hide()
    }

    final class Field: NSSearchField {
        /// Clicked, or given the cursor by a shortcut.
        var used: (() -> Void)?
        var focusRequest = 0

        override func mouseDown(with event: NSEvent) {
            used?()
            super.mouseDown(with: event)
        }

        /// Tried twice: a sidebar that is still sliding back in can't take the cursor yet.
        func focus() {
            for delay in [0.05, 0.4] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self else { return }
                    if currentEditor() == nil { window?.makeFirstResponder(self) }
                    if currentEditor() != nil { used?() }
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

    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: NativeSearchField
        weak var field: Field?
        let suggester = SearchSuggester()
        let list = SearchSuggestionWindow()

        init(_ parent: NativeSearchField) {
            self.parent = parent
            super.init()
            // A click elsewhere also takes the cursor out, so the player's keys work again.
            list.dismissed = { [weak self] in self?.leave() }
        }

        func showList() {
            guard let field else { return }
            if !list.isShown {
                suggester.showsAll = false
                suggester.update(field.stringValue)
            }
            list.show(under: field) {
                SearchSuggestionList(
                    suggester: suggester,
                    activate: { [weak self] in self?.activate($0) },
                    fill: { [weak self] in self?.fill($0) },
                    clear: { [weak self] in self?.confirmClear() },
                    dictate: { NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil) },
                    heightChanged: { [weak self] in self?.list.resize(to: $0) }
                )
            }
        }

        private func leave() {
            list.hide()
            if let field, field.currentEditor() != nil { field.window?.makeFirstResponder(nil) }
        }

        private func run(_ text: String, filter: QueryFilter? = nil) {
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            leave()
            parent.submit(text, filter)
        }

        private func activate(_ row: SearchSuggester.Row) {
            switch row {
            case .recent(let entry): run(entry.query, filter: entry.filter)
            case .suggestion(let suggestion): run(suggestion.text)
            }
        }

        /// The arrow at the end of a suggestion: into the field, to add to.
        private func fill(_ text: String) {
            guard let field else { return }
            field.stringValue = text
            field.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
            parent.changed(text)
            suggester.update(text)
        }

        private func confirmClear() {
            leave()
            let alert = NSAlert()
            alert.messageText = "Clear Search History?"
            alert.informativeText = "Permanently delete all search history."
            alert.addButton(withTitle: "Clear").hasDestructiveAction = true
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn { suggester.clearHistory() }
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            parent.changed(field.stringValue)
            suggester.update(field.stringValue)
            showList()
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            list.hide()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveDown(_:)):
                if list.isShown { suggester.move(1) } else { showList() }
            case #selector(NSResponder.moveUp(_:)):
                suggester.move(-1)
            case #selector(NSResponder.insertNewline(_:)):
                if list.isShown, let row = suggester.selectedRow {
                    activate(row)
                } else {
                    run(control.stringValue)
                }
            case #selector(NSResponder.cancelOperation(_:)):
                // Escape closes the list first, and empties the field the next time.
                guard list.isShown else { return false }
                list.hide()
            default:
                return false
            }
            return true
        }
    }
}
