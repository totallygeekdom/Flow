import SwiftUI
import FlowCore

/// The app's entry point. `@main` tells Swift to start here.
///
/// A SwiftUI app is made of *scenes*. We have two:
/// - `WindowGroup`: the main window (you can open several with ⌘N).
/// - `Settings`: the window macOS opens from Flow > Settings… (⌘,).
@main
struct FlowMacApp: App {
    /// Shared app state. `@State` keeps one instance alive for the app's lifetime.
    @State private var appState = AppState()
    @State private var playerController = PlayerController()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .environment(playerController)
                .frame(minWidth: 800, minHeight: 500)
        }
        .commands {
            SidebarCommands()
            GoCommands(appState: appState)
            PlaybackCommands(playerController: playerController)
        }

        Settings {
            SettingsView()
        }
    }
}
