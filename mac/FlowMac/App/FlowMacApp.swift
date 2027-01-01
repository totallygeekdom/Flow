import SwiftUI
import FlowCore

/// The app's entry point. `@main` tells Swift to start here.
///
/// A SwiftUI app is made of *scenes*. We have two:
/// - `WindowGroup`: the main window (you can open several with ⌘N).
/// - `SettingsWindow`: the window opened from Flow > Settings… (⌘,).
@main
struct FlowMacApp: App {
    /// Shared app state. `@State` keeps one instance alive for the app's lifetime.
    @State private var appState: AppState
    @State private var library: LibraryModel
    @State private var playerController: PlayerController
    @State private var downloads: DownloadManager
    @State private var notifications: NotificationsModel
    @State private var sync: SyncModel
    @State private var playOn: PlayOnModel

    init() {
        // The player tells the library what you watched, so both share one instance.
        let library = LibraryModel()
        _library = State(initialValue: library)
        let sync = SyncModel(library: library)
        _sync = State(initialValue: sync)
        let downloads = DownloadManager()
        _downloads = State(initialValue: downloads)
        let notifications = NotificationsModel(subscriptions: library.subscriptions)
        // Channels set to "Download new uploads" hand their finds to the downloads.
        notifications.onNewDownloads = { [weak downloads] videos in downloads?.deliver(newUploads: videos) }
        _notifications = State(initialValue: notifications)
        let player = PlayerController(library: library)
        player.downloadedCopy = { [weak downloads] id in downloads?.copy(of: id) }
        player.openedVideo = { [weak downloads, weak player] video in
            if downloads?.autoDownloadOpened(video) == true {
                player?.announce("Saving for offline") { downloads?.decline(video.id) }
            }
        }
        _playerController = State(initialValue: player)
        let appState = AppState()
        _appState = State(initialValue: appState)
        let playOn = PlayOnModel(player: player, appState: appState)
        _playOn = State(initialValue: playOn)
        sync.playOn = playOn
        // Listening with the picture off, in its own panel.
        ListeningWindow.shared.content = { inTitlebar in
            let view = ListeningWindowView(inTitlebar: inTitlebar)
                .environment(appState)
                .environment(player)
                .environment(library)
                .environment(downloads)
                .environment(notifications)
                .themed()
            // The lock covers the panel; the title bar controls are only switched off.
            return inTitlebar ? AnyView(view) : AnyView(view.appLockable())
        }
        // The video's full screen window.
        PlayerScreen.content = { tab in
            AnyView(PlayerScreenView()
                .environment(tab)
                .environment(player)
                .environment(library)
                .environment(downloads)
                .environment(notifications)
                .environment(playOn)
                .themed()
                .appLockable())
        }
        PlayerScreen.title = { tab in
            AnyView(PlayerScreenTitle()
                .environment(tab)
                .environment(player))
        }
        // Set as early as possible, so a link that launched the app isn't lost.
        DispatchQueue.main.async { NSApp.servicesProvider = LinkOpener.shared }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .environment(playOn)
                .environment(playerController)
                .environment(library)
                .environment(sync)
                .environment(downloads)
                .environment(notifications)
                .task { await sync.start() }
                .task { await notifications.keepChecking() }
                .task { await WidgetFeed.keepCurrent(library: library, downloads: downloads) }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                    Task { await WidgetFeed.update(library: library, downloads: downloads) }
                }
                .task { await AutoBackup.keepRunning(library) }
                .modifier(OpenedFromOutside(appState: appState, player: playerController, library: library))
                .modifier(FirstRunSetup(library: library, player: playerController, notifications: notifications))
                .task { AppTheme.apply() }
                .task { Language.apply() }
                .wellbeing(playerController)
                .appLockable()
                .themed()
                .followsDeepFlow { playerController.pause() }
                .frame(minWidth: 800, minHeight: 500)
                .task { BreakReminder.shared.start() }
                .task { FullScreenTitleBar.start() }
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
            LinkCommands()
            GoCommands(appState: appState)
            PlaybackCommands(playerController: playerController, appState: appState)
            DeepFlowCommands()
        }

        SettingsWindow {
            SettingsView()
                .environment(library)
                .environment(sync)
                .environment(playerController)
                .environment(downloads)
                .environment(notifications)
                .appLockable()
                .themed()
        }
    }
}
