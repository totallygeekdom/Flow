import AppKit
import SwiftUI

/// The search button on Shorts. It opens into a field of its own, at the right of the title bar,
/// and searches Shorts only, as Android's does. The sidebar's field stays the app's general search.
struct ShortsSearchButton: View {
    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @State private var searching = false

    var body: some View {
        if searching {
            ShortsSearchField(submit: submit, close: { searching = false })
                .frame(width: 220)
        } else {
            IconButton("Search Shorts", systemImage: "magnifyingglass") { searching = true }
        }
    }

    private func submit(_ text: String, filter: QueryFilter?) {
        searching = false
        Task { await appState.searchShorts(text, filter: filter, library: library) }
    }
}

private struct ShortsSearchField: NSViewRepresentable {
    let submit: (String, QueryFilter?) -> Void
    let close: () -> Void

    final class Field: NSSearchField {
        var pressed: ((NSEvent) -> Void)?
        var appeared: (() -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            // A click on the page takes no focus from a field, so it's watched for.
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                MainActor.assumeIsolated { self?.pressed?(event) }
                return event
            }
            // Once the toolbar has put it in place.
            DispatchQueue.main.async { [weak self] in
                guard let self, window?.makeFirstResponder(self) == true else { return }
                appeared?()
            }
        }
    }

    /// Recent searches and YouTube's suggestions as you type: the sidebar field's own list.
    @MainActor
    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: ShortsSearchField
        weak var field: Field?
        let suggester = SearchSuggester()
        let list = SearchSuggestionWindow()

        init(_ parent: ShortsSearchField) {
            self.parent = parent
            super.init()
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
                    clear: { [weak self] in
                        self?.list.hide()
                        self?.suggester.confirmClear()
                    },
                    contentChanged: { [weak self] in self?.list.refit() }
                )
            }
        }

        func pressed(_ event: NSEvent) {
            guard let field, !list.owns(event.window) else { return }
            if event.window === field.window, field.bounds.contains(field.convert(event.locationInWindow, from: nil)) {
                return showList()
            }
            list.hide()
            if field.stringValue.isEmpty { parent.close() }
        }

        private func run(_ text: String, filter: QueryFilter? = nil) {
            guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            list.hide()
            parent.submit(text, filter)
        }

        private func activate(_ row: SearchSuggester.Row) {
            switch row {
            case .recent(let entry): run(entry.query, filter: entry.filter)
            case .suggestion(let suggestion): run(suggestion.text)
            }
        }

        private func fill(_ text: String) {
            guard let field else { return }
            field.stringValue = text
            field.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
            suggester.update(text)
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field, field.currentEditor() != nil else { return }
            suggester.update(field.stringValue)
            showList()
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            list.hide()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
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
                list.hide()
                parent.close()
            default:
                return false
            }
            return true
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.placeholderString = "Search Shorts"
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Search Shorts")
        context.coordinator.field = field
        field.pressed = { [weak coordinator = context.coordinator] in coordinator?.pressed($0) }
        field.appeared = { [weak coordinator = context.coordinator] in coordinator?.showList() }
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
    }

    static func dismantleNSView(_ field: Field, coordinator: Coordinator) {
        coordinator.list.hide()
    }
}
