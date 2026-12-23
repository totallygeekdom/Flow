import SwiftUI
import FlowCore

/// Adds a "Go" menu to the menu bar with ⌘1–⌘4 to switch sections.
///
/// Menus and keyboard shortcuts are what make an app feel like a Mac app.
struct GoCommands: Commands {
    let appState: AppState

    var body: some Commands {
        CommandMenu("Go") {
            Button("Back") { appState.completeBack() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(!appState.canGoBack)
            Divider()
            ForEach(SidebarItem.allCases) { item in
                Button(item.title) {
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
