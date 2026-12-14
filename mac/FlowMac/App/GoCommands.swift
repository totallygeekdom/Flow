import SwiftUI
import FlowCore

/// Adds a "Go" menu to the menu bar with ⌘1–⌘4 to switch sections.
///
/// Menus and keyboard shortcuts are what make an app feel like a Mac app.
struct GoCommands: Commands {
    let appState: AppState

    var body: some Commands {
        CommandMenu("Go") {
            Button("Back") {
                if !appState.path.isEmpty { appState.path.removeLast() }
            }
            .keyboardShortcut("[", modifiers: .command)
            Divider()
            ForEach(SidebarItem.allCases) { item in
                Button(item.title) {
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
