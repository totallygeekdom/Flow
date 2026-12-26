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
            page: "\(appState.selectedSection?.rawValue ?? "") \(appState.path.count) \(appState.openedVideo?.id ?? "") \(appState.isVideoFullscreen) \(appState.isTheaterMode)",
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
    /// Changes when a page or video opens or goes full screen, which takes the cursor out.
    let page: String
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
        field.released = { [weak list = context.coordinator.list] in list?.hide() }
        field.isSuggestionWindow = { [weak list = context.coordinator.list] in list?.owns($0) ?? false }
        field.page = page
        return field
    }

    func updateNSView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
        // Before a focus request, which can arrive in the same update (⌘F in theater mode).
        if field.page != page {
            field.page = page
            field.release()
        }
        if field.focusRequest != focusRequest {
            field.focusRequest = focusRequest
            field.focus()
        }
    }

    static func dismantleNSView(_ field: Field, coordinator: Coordinator) {
        field.release()
        coordinator.list.hide()
    }

    /// Takes the cursor only when you ask for it (a click, Tab, ⌘F) and gives it up as soon as you
    /// do something else, so Space and the arrows reach the player. Left alone, macOS hands a
    /// window's first text field the cursor, and a click on the page never takes it away.
    final class Field: NSSearchField {
        /// Clicked, or given the cursor by a shortcut.
        var used: (() -> Void)?
        /// The cursor was taken out.
        var released: (() -> Void)?
        var isSuggestionWindow: (NSWindow?) -> Bool = { _ in false }
        var focusRequest = 0
        var page = ""

        /// A shortcut's request still waiting for the sidebar to be there.
        private var isPending = false
        private var isAsked = false
        private var monitor: Any?
        private var fullScreenObserver: NSObjectProtocol?

        private var isWanted: Bool {
            if isAsked { return true }
            guard let event = NSApp.currentEvent, event.window === window else { return false }
            switch event.type {
            case .leftMouseDown, .rightMouseDown: return isInside(event)
            case .keyDown: return event.keyCode == 48  // Tab
            default: return false
            }
        }

        override var acceptsFirstResponder: Bool { isWanted && super.acceptsFirstResponder }

        override func becomeFirstResponder() -> Bool {
            guard isWanted, super.becomeFirstResponder() else { return false }
            watch()
            return true
        }

        override func mouseDown(with event: NSEvent) {
            used?()
            super.mouseDown(with: event)
        }

        /// Tried twice: a sidebar that is still sliding back in can't take the cursor yet.
        func focus() {
            isPending = true
            for delay in [0.05, 0.4] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, isPending else { return }
                    if currentEditor() == nil {
                        isAsked = true
                        window?.makeFirstResponder(self)
                        isAsked = false
                    }
                    if currentEditor() != nil {
                        isPending = false
                        used?()
                    }
                }
            }
        }

        func release() {
            isPending = false
            stopWatching()
            if currentEditor() != nil { window?.makeFirstResponder(nil) }
            released?()
        }

        override func viewDidHide() {
            super.viewDidHide()
            release()
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil { release() }
            super.viewWillMove(toWindow: newWindow)
        }

        private func isInside(_ event: NSEvent) -> Bool {
            bounds.contains(convert(event.locationInWindow, from: nil))
        }

        /// While the cursor is here: a click anywhere else, or the window going full screen, ends it.
        private func watch() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
            ) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self, !self.isSuggestionWindow(event.window),
                          event.window !== self.window || !self.isInside(event) else { return }
                    self.release()
                }
                return event
            }
            guard let window else { return }
            fullScreenObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.release() }
            }
        }

        private func stopWatching() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            if let fullScreenObserver { NotificationCenter.default.removeObserver(fullScreenObserver) }
            fullScreenObserver = nil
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
            // Leaving the app or resizing closes the list and takes the cursor out.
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
            field?.release()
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
            // Emptied while the cursor is elsewhere: nothing to hang a list from.
            guard field.currentEditor() != nil else { return }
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
                // Escape closes the list and gives the keys back; the field's ✕ empties it.
                leave()
            default:
                return false
            }
            return true
        }
    }
}
