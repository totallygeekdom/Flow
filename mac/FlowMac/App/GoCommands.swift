import SwiftUI
import FlowCore

/// Adds a "Go" menu to the menu bar with ⌘1–⌘4 to switch sections.
///
/// Menus and keyboard shortcuts are what make an app feel like a Mac app.
struct GoCommands: Commands {
    /// The front tab's place in the app.
    private var appState: AppState? { AppTabs.shared.front }

    var body: some Commands {
        CommandMenu("Go") {
            Button("Back") { appState?.completeBack() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(appState?.canGoBack != true)
            // A page with a filter of its own (Subscriptions, a playlist) takes ⌘F for that.
            Button("Search YouTube") { appState?.focusSearch() }
                .keyboardShortcut("f", modifiers: .command)
            Divider()
            ForEach(SidebarItem.allCases) { item in
                Button(item.title) {
                    guard let appState else { return }
                    // Search is a field, not a page to switch to.
                    if item == .search { return appState.focusSearch() }
                    // Choosing the section you're in goes back to its first page; on Home's, it scrolls up or refreshes.
                    if appState.selectedSection == item { appState.reselect(item) }
                    appState.selectedSection = item
                }
                .keyboardShortcut(
                    KeyEquivalent(Character(String(item.shortcutNumber))),
                    modifiers: .command
                )
            }
        }
    }
}
