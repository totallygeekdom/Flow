import AppKit
import SwiftUI
import FlowCore

// Tabs and windows. On the Mac a tab is a window, so each gets its own `AppState` (its section,
// pages, back history and search), made by `TabRoot`. The library, downloads, notifications and the
// player are shared by all of them.
//
// Two things need to know which tab is which:
// - Menus, links and pop-ups act on the *front* tab, the last one that had the keyboard.
// - There is one player, so one video or Shorts page has it at a time (`PlayerController.pageOwner`).
//   A page in another tab keeps its place and offers to play there.

@MainActor
@Observable
final class AppTabs {
    static let shared = AppTabs()

    /// The tab the menus act on.
    private(set) var front: AppState?
    @ObservationIgnored private var tabs: [AppState] = []
    @ObservationIgnored private var player: PlayerController?
    @ObservationIgnored private var startedServices = false
    @ObservationIgnored private var offeredFirstRun = false

    private init() {
        let center = NotificationCenter.default
        center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated { AppTabs.shared.becameKey(note.object as? NSWindow) }
        }
        center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated { AppTabs.shared.closing(note.object as? NSWindow) }
        }
    }

    /// What runs once for the whole app, however many tabs are open. Its tasks belong to no
    /// window, so closing the first tab doesn't stop them.
    func startServices(library: LibraryModel, player: PlayerController, downloads: DownloadManager,
                       notifications: NotificationsModel) {
        guard !startedServices else { return }
        startedServices = true
        self.player = player
        Task { await notifications.keepChecking() }
        Task { await WidgetFeed.keepCurrent(library: library, downloads: downloads) }
        Task { await AutoBackup.keepRunning(library) }
        BreakReminder.shared.start()
        FullScreenTitleBar.start()
        Recap.start(library.data)
        // Coming back from Picture in Picture with no video page up.
        player.openVideoPage = { video in AppTabs.shared.playbackTab?.open(video) }
    }

    /// True once: the first-run setup belongs to one window only.
    func takeFirstRun() -> Bool {
        defer { offeredFirstRun = true }
        return !offeredFirstRun
    }

    /// A tab's window is up.
    func add(_ tab: AppState, window: NSWindow) {
        tab.videoWindow = window
        if !tabs.contains(where: { $0 === tab }) { tabs.append(tab) }
        if window.isKeyWindow || front == nil { front = tab }
    }

    private func becameKey(_ window: NSWindow?) {
        guard let window, let tab = tabs.first(where: { $0.videoWindow === window }), tab !== front else { return }
        front = tab
    }

    /// Open, though perhaps behind another tab or in the Dock.
    private func isOpen(_ tab: AppState) -> Bool {
        guard let window = tab.videoWindow else { return false }
        return window.isVisible || window.isMiniaturized || (window.tabbedWindows?.count ?? 0) > 1
    }

    /// The tab that carries playback on: the one that has the player, or the front one.
    var playbackTab: AppState? {
        let owner = tabs.first { $0.tabID == player?.pageOwner }
        return [owner, front].compactMap { $0 }.first(where: isOpen) ?? front ?? owner
    }

    /// Closing the tab that shows the video closes the video. Closing the only window leaves it
    /// playing, as it always has.
    private func closing(_ window: NSWindow?) {
        guard let window, let index = tabs.firstIndex(where: { $0.videoWindow === window }) else { return }
        let tab = tabs.remove(at: index)
        let others = tabs.filter(isOpen)
        if front === tab { front = others.last ?? tab }
        guard !others.isEmpty, let player, player.pageOwner == tab.tabID,
              tab.openedVideo != nil || player.loopsCurrentVideo,
              player.pictureInPicture?.isPictureInPictureActive != true else { return }
        player.stop()
    }

    /// File > New Tab. SwiftUI's windows answer the same message as the tab bar's + button.
    func newTab() {
        NSApp.sendAction(#selector(NSResponder.newWindowForTab(_:)), to: nil, from: nil)
    }
}

/// Tells `AppTabs` which window a tab is in.
struct TabWindowReader: NSViewRepresentable {
    let tab: AppState

    final class Probe: NSView {
        var tab: AppState?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window, let tab { AppTabs.shared.add(tab, window: window) }
        }
    }

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.tab = tab
        return probe
    }

    func updateNSView(_ view: Probe, context: Context) {}
}

struct TabCommands: Commands {
    var body: some Commands {
        CommandGroup(before: .newItem) {
            Button("New Tab") { AppTabs.shared.newTab() }
                .keyboardShortcut("t", modifiers: .command)
                .disabled(AppTabs.shared.front == nil)
        }
    }
}
