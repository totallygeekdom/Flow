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
    @State private var downloads: DownloadManager

    init() {
        // The player tells the library what you watched, so both share one instance.
        let library = LibraryModel()
        _library = State(initialValue: library)
        let downloads = DownloadManager()
        _downloads = State(initialValue: downloads)
        let player = PlayerController(library: library)
        player.downloadedCopy = { [weak downloads] id in downloads?.copy(of: id) }
        player.openedVideo = { [weak downloads, weak player] video in
            if downloads?.autoDownloadOpened(video) == true {
                player?.announce("Saving for offline") { downloads?.decline(video.id) }
            }
        }
        _playerController = State(initialValue: player)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .environment(playerController)
                .environment(library)
                .environment(downloads)
                .frame(minWidth: 800, minHeight: 500)
                .task { BreakReminder.shared.start() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    playerController.finishCurrentVideo()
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
                .environment(downloads)
        }
        // The window can be dragged larger than its smallest layout.
        .windowResizability(.contentMinSize)
    }
}
