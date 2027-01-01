import SwiftUI
import FlowCore

/// The app's entry point. `@main` tells Swift to start here.
///
/// A SwiftUI app is made of *scenes*. We have two:
/// - `WindowGroup`: the main window (you can open several with ⌘N, or tabs with ⌘T).
/// - `SettingsWindow`: the window opened from Flow > Settings… (⌘,).
@main
struct FlowMacApp: App {
    // Shared by every window and tab. `@State` keeps one instance alive for the app's lifetime.
    @State private var library: LibraryModel
    @State private var playerController: PlayerController
    @State private var downloads: DownloadManager
    @State private var notifications: NotificationsModel
    @State private var sync: SyncModel
    @State private var playOn: PlayOnModel

    init() {
        // First of all: which profile's files and settings everything below opens.
        ProfilesModel.attach()
        ImageCache.apply()
        // The player tells the library what you watched, so both share one instance.
        let library = LibraryModel()
        _library = State(initialValue: library)
        let sync = SyncModel(library: library)
        _sync = State(initialValue: sync)
        // Only the main profile syncs for now. These would send this library to the linked
        // devices, or leave their group when a backup replaces it.
        if !ProfileStorage.running.isDefault {
            library.onSaved = nil
            library.onReplaced = nil
        }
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
        let playOn = PlayOnModel(player: player)
        _playOn = State(initialValue: playOn)
        sync.playOn = playOn
        let profiles = ProfilesModel.shared
        profiles.refusal = { [weak sync] in
            if sync?.isSyncing == true { return "Wait for sync to finish to switch profiles" }
            if AutoBackup.isRunning { return "Wait for the backup to finish to switch profiles" }
            return nil
        }
        profiles.beforeSwitch = { [weak player] in
            player?.finishCurrentVideo()
            player?.stop()
            // What that taught is recorded in the background; give it a moment, then write it out.
            try? await Task.sleep(for: .milliseconds(500))
            try? await SharedRecommendations.awaitWrites()
            Recap.flush()
            // Keeps this profile for the master backup, which reads a closed profile from it.
            if let slice = try? await BackupExporter.profileData(.master, library: library.data) {
                try? slice.write(to: ProfileStorage.directory.appendingPathComponent(MasterBackup.sliceName),
                                 options: .atomic)
            }
        }
        // Listening with the picture off, in its own panel.
        ListeningWindow.shared.content = { inTitlebar in
            let view = ListeningWindowView(inTitlebar: inTitlebar)
                .environment(AppTabs.shared.playbackTab ?? AppState())
                .environment(player)
                .environment(library)
                .environment(downloads)
                .environment(notifications)
                .themed()
            // The lock covers the panel; the title bar controls are only switched off.
            return inTitlebar ? AnyView(view.profileSettings()) : AnyView(view.appLockable().profileSettings())
        }
        // The chat popped out of the video page.
        ChatWindow.shared.content = {
            AnyView(ChatWindowView()
                .environment(player)
                .themed()
                .appLockable()
                .profileSettings())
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
                .appLockable()
                .profileSettings())
        }
        PlayerScreen.title = { tab in
            AnyView(PlayerScreenTitle()
                .environment(tab)
                .environment(player)
                .profileSettings())
        }
        // Set as early as possible, so a link that launched the app isn't lost.
        DispatchQueue.main.async { NSApp.servicesProvider = LinkOpener.shared }
    }

    var body: some Scene {
        WindowGroup {
            TabRoot()
                .environment(playOn)
                .environment(playerController)
                .environment(library)
                .environment(sync)
                .environment(downloads)
                .environment(notifications)
                // Once per launch however many windows open; it does nothing until this Mac is linked.
                .task { if ProfileStorage.running.isDefault { await sync.start() } }
                .task {
                    await ProfilesModel.shared.load()
                    await ProfilesModel.shared.applyPending(library: library, player: playerController)
                }
                .profileSettings()
        }
        .commands {
            SidebarCommands()
            TabCommands()
            LinkCommands()
            GoCommands()
            PlaybackCommands(playerController: playerController)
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
                .profileSettings()
        }
    }
}

/// One window or tab, with its own place in the app.
private struct TabRoot: View {
    @Environment(PlayerController.self) private var playerController
    @Environment(LibraryModel.self) private var library
    @Environment(DownloadManager.self) private var downloads
    @Environment(NotificationsModel.self) private var notifications
    /// This tab's section, pages and search.
    @State private var appState = AppState()

    var body: some View {
        ContentView()
            .environment(appState)
            .background(TabWindowReader(tab: appState))
            .task {
                AppTabs.shared.startServices(library: library, player: playerController,
                                             downloads: downloads, notifications: notifications)
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                Task { await WidgetFeed.update(library: library, downloads: downloads) }
            }
            .modifier(OpenedFromOutside(appState: appState, player: playerController, library: library))
            .modifier(FirstRunSetup(library: library, player: playerController, notifications: notifications))
            .task { AppTheme.apply() }
            .modifier(FollowsAppIcon())
            .task { Language.apply() }
            .wellbeing(playerController, tab: appState)
            .appLockable()
            .themed()
            .followsDeepFlow { playerController.pause() }
            .frame(minWidth: 800, minHeight: 500)
            .background(NoTitleBarSeparator())
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                playerController.finishCurrentVideo()
                Recap.flush()
            }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
                Recap.checkpoint()
            }
    }
}

extension View {
    /// Makes every `@AppStorage` inside read and write the running profile's settings. Settings the
    /// whole Mac shares say `store: .standard` themselves. Goes last, outside every other modifier.
    func profileSettings() -> some View { defaultAppStorage(.profile) }
}
