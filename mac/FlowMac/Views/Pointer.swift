import SwiftUI

extension View {
    /// The pointing hand over something you can click: video cards, channel names and pictures, and
    /// the app's own buttons. Toolbar and Settings controls keep the normal Mac arrow.
    func clickable() -> some View { modifier(Clickable()) }

    /// Text you can select and copy, but only while its page is the one on screen (see `pageSelection()`).
    func selectableText() -> some View { modifier(SelectableText()) }

    /// Put on a page with selectable text. After going back out of such a page the pointer stayed a
    /// text cursor over the whole window until you switched sidebar sections, so a page that has been
    /// left or covered stops offering selection, and the arrow is put back.
    func pageSelection() -> some View { modifier(PageSelection()) }
}

private struct Clickable: ViewModifier {
    @Environment(\.isPageHidden) private var isPageHidden

    func body(content: Content) -> some View {
        content.pointerStyle(isPageHidden ? nil : .link)
    }
}

private struct SelectableText: ViewModifier {
    @Environment(\.isPageHidden) private var isPageHidden

    func body(content: Content) -> some View {
        if isPageHidden {
            content.textSelection(.disabled)
        } else {
            content.textSelection(.enabled)
        }
    }
}

private struct PageSelection: ViewModifier {
    @Environment(AppState.self) private var appState
    @Environment(\.isOverStack) private var isOverStack
    @Environment(\.isPageHidden) private var isCovered
    @State private var depth: Int?
    @State private var isHidden = false

    func body(content: Content) -> some View {
        content
            .environment(\.isPageHidden, isCovered || isHidden || (!isOverStack && appState.openedVideo != nil))
            .onAppear {
                depth = appState.path.count
                isHidden = false
            }
            .onChange(of: appState.path.count) { _, count in
                guard let depth else { return }
                isHidden = count != depth
                if isHidden { NSCursor.arrow.set() }
            }
            .onDisappear {
                isHidden = true
                NSCursor.arrow.set()
            }
    }
}
