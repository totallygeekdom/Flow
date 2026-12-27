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

    private func submit(_ text: String) {
        searching = false
        Task { await appState.searchShorts(text, library: library) }
    }
}

private struct ShortsSearchField: NSViewRepresentable {
    let submit: (String) -> Void
    let close: () -> Void

    final class Field: NSSearchField {
        var clickedAway: (() -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            // A click on the page takes no focus from a field, so it's watched for.
            monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, self.stringValue.isEmpty else { return }
                    let inside = event.window === self.window
                        && self.bounds.contains(self.convert(event.locationInWindow, from: nil))
                    if !inside { self.clickedAway?() }
                }
                return event
            }
            // Once the toolbar has put it in place.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                window?.makeFirstResponder(self)
            }
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: ShortsSearchField
        init(_ parent: ShortsSearchField) { self.parent = parent }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            if command == #selector(NSResponder.cancelOperation(_:)) {
                parent.close()
                return true
            }
            if command == #selector(NSResponder.insertNewline(_:)) {
                let text = control.stringValue.trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { parent.submit(text) }
                return true
            }
            return false
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> Field {
        let field = Field()
        field.placeholderString = "Search Shorts"
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Search Shorts")
        field.clickedAway = close
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        field.clickedAway = close
    }
}
