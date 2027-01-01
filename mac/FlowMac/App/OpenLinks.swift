import SwiftUI
import AppKit
import FlowCore

/// Android opens YouTube links tapped or shared in other apps. A Mac only gives web links to the
/// default browser, so Flow takes them three other ways: the "Open in Flow" service on a
/// right-clicked link, dropping a link on the window, and File > Open Link from Clipboard.
/// Each goes through Search, which already reads links the way Android does.
@MainActor
final class LinkOpener: NSObject {
    static let shared = LinkOpener()

    /// The front tab, once a window is up.
    private var appState: AppState? { attached ? AppTabs.shared.front : nil }
    private var attached = false
    private var player: PlayerController?
    /// A link that arrived before the window was up.
    private var waiting: String?

    func attach(player: PlayerController) {
        attached = true
        self.player = player
        if let text = waiting {
            waiting = nil
            open(text)
        }
    }

    func open(_ text: String) {
        guard let appState else {
            waiting = text
            return
        }
        let link = text.trimmingCharacters(in: .whitespacesAndNewlines)
        NSApp.activate()
        Task {
            // Nothing opens or starts playing behind App lock.
            while AppLock.shared.locked { try? await Task.sleep(for: .milliseconds(300)) }
            let submission = await SharedEngine.submission(link)
            if case .search = submission {
                NSSound.beep()
                return
            }
            appState.setVideoFullscreen(false)
            // Android's "Shared links": offer choices first, so what's playing isn't lost.
            if case .video(let id, false) = submission, asks {
                appState.sharedLink = (try? await SharedEngine.player(videoId: id))?.video
                    ?? Video(id: id, title: "Shared video", channelName: "")
                return
            }
            appState.isTheaterMode = false
            appState.selectedSection = .search
            appState.pendingSearch = link
        }
    }

    private var asks: Bool {
        switch UserDefaults.standard.string(forKey: "sharedLinkAction") ?? "ASK_WHILE_PLAYING" {
        case "PLAY": false
        case "ALWAYS_ASK": true
        default: player?.nowPlaying != nil
        }
    }

    /// A video the library doesn't hold, such as a download's.
    func playNow(_ id: String) {
        Task {
            let video = (try? await SharedEngine.player(videoId: id))?.video ?? Video(id: id, title: "", channelName: "")
            appState?.open(video)
        }
    }

    /// Flow Recap, asked for from the Settings window, opened in the main window.
    func openRecap() {
        guard let appState, let window = appState.videoWindow, window.isVisible || window.isMiniaturized else {
            NSSound.beep()
            return
        }
        appState.setVideoFullscreen(false)
        appState.isTheaterMode = false
        appState.path.append(RecapPage())
        window.makeKeyAndOrderFront(nil)
    }

    func openClipboard() {
        if let text = NSPasteboard.general.string(forType: .string) { open(text) } else { NSSound.beep() }
    }

    /// The "Open in Flow" service, named in FlowMac-Info.plist.
    @objc func openLink(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>?) {
        if let text = pasteboard.string(forType: .string) ?? pasteboard.string(forType: .URL) { open(text) }
    }
}

/// The choices for a shared video, and playlist files opened from Finder.
struct OpenedFromOutside: ViewModifier {
    let appState: AppState
    let player: PlayerController
    let library: LibraryModel

    func body(content: Content) -> some View {
        content
            .task { LinkOpener.shared.attach(player: player) }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first(where: { !$0.isFileURL }) else { return false }
                LinkOpener.shared.open(url.absoluteString)
                return true
            }
            // Opened in this window rather than a new one.
            .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
            .onOpenURL { url in
                if url.isFileURL {
                    library.importPlaylists([url])
                } else if url.scheme == "flowmac" {
                    openFromWidget(url)
                }
            }
            .confirmationDialog(appState.sharedLink?.title ?? "", isPresented: Binding(
                get: { appState.sharedLink != nil }, set: { if !$0 { appState.sharedLink = nil } }
            ), presenting: appState.sharedLink) { video in
                Button("Play now") {
                    appState.isTheaterMode = false
                    appState.open(video)
                }
                Button("Play next") { player.addToQueueNext(video) }
                Button("Add to queue") { player.addToQueue(video) }
                Button(library.isInWatchLater(video) ? "Remove from Watch Later" : "Watch Later") {
                    library.menuToggleWatchLater(video)
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Play now replaces what is playing.")
            }
    }
}

extension OpenedFromOutside {
    /// A click on a widget: a video, or one of the app's pages.
    fileprivate func openFromWidget(_ url: URL) {
        let id = url.lastPathComponent
        Task {
            while AppLock.shared.locked { try? await Task.sleep(for: .milliseconds(300)) }
            appState.isTheaterMode = false
            func show(_ section: SidebarItem, _ page: (any Hashable)? = nil) {
                appState.selectedSection = section
                // Changing section empties the stack, so the page goes on after that.
                Task {
                    appState.dismissVideo()
                    appState.path = NavigationPath()
                    if let page { appState.path.append(page) }
                }
            }
            switch url.host() {
            case "video":
                if let video = library.data.history.first(where: { $0.video.id == id })?.video
                    ?? library.data.watchLater.first(where: { $0.id == id }) {
                    appState.open(video)
                } else {
                    LinkOpener.shared.playNow(id)
                }
            case "search": appState.focusSearch()
            case "history": show(.library, HistoryPage())
            case "downloads": show(.library, DownloadsPage())
            case "recap": show(.library, RecapPage())
            case "shorts": show(.shorts)
            case "subscriptions": show(.subscriptions)
            case "library": show(.library)
            case "playlist":
                if id == WidgetSnapshot.watchLaterID {
                    show(.library, WatchLaterPage())
                } else if let playlist = library.data.userPlaylists.first(where: { $0.id == id }) {
                    show(.library, playlist)
                }
            default: break
            }
        }
    }
}

struct LinkCommands: Commands {
    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Open Link from Clipboard") { LinkOpener.shared.openClipboard() }
                .keyboardShortcut("o", modifiers: [.command, .shift])
        }
    }
}
