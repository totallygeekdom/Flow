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
    @State private var library: LibraryModel
    @State private var playerController: PlayerController
    @State private var downloads = DownloadManager()
    @State private var notifications: NotificationsModel

    init() {
        // The player tells the library what you watched, so both share one instance.
        let library = LibraryModel()
        _library = State(initialValue: library)
        _notifications = State(initialValue: NotificationsModel(subscriptions: library.subscriptions))
        _playerController = State(initialValue: PlayerController(library: library))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .environment(playerController)
                .environment(library)
                .environment(downloads)
                .environment(notifications)
                .task { await notifications.keepChecking() }
                .frame(minWidth: 800, minHeight: 500)
                .task { BreakReminder.shared.start() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    playerController.finishCurrentVideo()
                    Recap.flush()
                }
                .task { Recap.start(library.data) }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                    Recap.checkpoint()
                }
        }
        .commands {
            SidebarCommands()
            GoCommands(appState: appState)
            PlaybackCommands(playerController: playerController)
        }

        Settings {
            SettingsView()
                .environment(library)
                .environment(playerController)
                .environment(notifications)
        }
        // The window can be dragged larger than its smallest layout.
        .windowResizability(.contentMinSize)
    }
}
