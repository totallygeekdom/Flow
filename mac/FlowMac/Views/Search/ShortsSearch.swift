import AppKit
import SwiftUI
import FlowCore

/// The search field on Shorts: the same title bar field as Subscriptions has, searching Shorts
/// only, as Android's does. Under it, the sidebar search's list of recent searches and suggestions.
struct ShortsSearch: ViewModifier {
    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @State private var query = ""
    @FocusState private var isSearching: Bool

    func body(content: Content) -> some View {
        content
            // A full field while there's room; macOS folds it into a button in a narrow window.
            .searchable(text: $query, placement: .toolbar, prompt: "Search Shorts")
            .searchFocused($isSearching)
            .onSubmit(of: .search) { submit(query, filter: nil) }
            .background(ShortsSuggestions(
                query: query, isSearching: isSearching,
                submit: submit,
                fill: { query = $0 },
                leave: {
                    isSearching = false
                    // Space and the arrows go back to the Short.
                    appState.shortsKeysRequest += 1
                }
            ))
    }

    private func submit(_ text: String, filter: QueryFilter?) {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        query = ""
        isSearching = false
        Task { await appState.searchShorts(text, filter: filter, library: library) }
    }
}

/// Hangs the suggestion list from the system's field and works it: the field is SwiftUI's, so the
/// keys and clicks the list needs are watched for while the cursor is in it.
private struct ShortsSuggestions: NSViewRepresentable {
    let query: String
    let isSearching: Bool
    let submit: (String, QueryFilter?) -> Void
    let fill: (String) -> Void
    let leave: () -> Void

    @MainActor
    final class Watcher: NSView {
        var actions: ShortsSuggestions?
        private let suggester = SearchSuggester()
        private let list = SearchSuggestionWindow()
        private var monitor: Any?
        private var appeared = Date.distantPast
        private var query = ""

        // It's only here to know the window.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { stop() } else { appeared = .now }
        }

        private var field: NSSearchField? {
            window?.toolbar?.items.lazy.compactMap { ($0 as? NSSearchToolbarItem)?.searchField }.first
        }

        func update(query: String, isSearching: Bool) {
            guard isSearching, window != nil else { return stop() }
            // macOS may hand a new page's field the cursor unasked, and the keys are the Short's.
            if appeared.timeIntervalSinceNow > -0.7 {
                return DispatchQueue.main.async { [weak self] in
                    self?.window?.makeFirstResponder(nil)
                    self?.actions?.leave()
                }
            }
            let changed = query != self.query
            self.query = query
            if monitor == nil {
                watch()
                suggester.showsAll = false
                show()
            } else if changed {
                show()
            }
        }

        private func show() {
            suggester.update(query)
            guard let field else { return }
            list.show(under: field) {
                SearchSuggestionList(
                    suggester: suggester,
                    activate: { [weak self] in self?.activate($0) },
                    fill: { [weak self] in self?.actions?.fill($0) },
                    clear: { [weak self] in
                        self?.close()
                        self?.suggester.confirmClear()
                    },
                    contentChanged: { [weak self] in self?.list.refit() }
                )
            }
        }

        private func activate(_ row: SearchSuggester.Row) {
            stop()
            switch row {
            case .recent(let entry): actions?.submit(entry.query, entry.filter)
            case .suggestion(let suggestion): actions?.submit(suggestion.text, nil)
            }
        }

        private func close() {
            stop()
            window?.makeFirstResponder(nil)
            actions?.leave()
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            list.hide()
        }

        private func watch() {
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
                // The event can't be handed across actors, so only the answer comes back.
                nonisolated(unsafe) let seen = event
                let kept = MainActor.assumeIsolated { self.map { $0.handle(seen) != nil } ?? true }
                return kept ? event : nil
            }
        }

        /// Nil when the list has used the event up.
        private func handle(_ event: NSEvent) -> NSEvent? {
            if event.type == .leftMouseDown {
                guard !list.owns(event.window), let field else { return event }
                let inField = event.window === field.window
                    && field.bounds.contains(field.convert(event.locationInWindow, from: nil))
                if !inField { close() }
                return event
            }
            guard event.window === window else { return event }
            switch event.keyCode {
            case 125: suggester.move(1)
            case 126: suggester.move(-1)
            case 36, 76:
                guard let row = suggester.selectedRow else { return event }
                activate(row)
            case 53:
                close()
                actions?.fill("")
            default:
                return event
            }
            return nil
        }
    }

    func makeNSView(context: Context) -> Watcher { Watcher() }

    func updateNSView(_ view: Watcher, context: Context) {
        view.actions = self
        view.update(query: query, isSearching: isSearching)
    }

    static func dismantleNSView(_ view: Watcher, coordinator: ()) {
        view.stop()
    }
}
