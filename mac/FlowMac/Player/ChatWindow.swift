import AppKit
import Observation
import SwiftUI

extension PlayerController {
    /// Where the loaded video's chat starts: the live chat of a stream, or the replay of a
    /// finished one.
    var chatSource: (videoId: String, token: String, isReplay: Bool)? {
        guard let info, let token = info.isLive ? liveChatToken : chatReplayToken else { return nil }
        return (info.video.id, token, !info.isLive)
    }
}

/// Live chat (or its replay) in a window of its own, like "Pop out chat" on YouTube's website.
/// Android has no such thing; what's in it is the video page's chat panel, run by Android's code.
///
/// It follows whatever the shared player is playing, not the page it came from, so it carries on
/// in the mini player and in full screen. While it's open the video pages hold no chat of their own.
///
/// It's an AppKit panel, not a SwiftUI scene, because only that can be told to float over a full
/// screen video.
@MainActor @Observable
final class ChatWindow: NSObject, NSWindowDelegate, NSToolbarDelegate {
    static let shared = ChatWindow()
    static let onTopKey = "chatWindowOnTop"
    private static let frameName = "liveChatWindow"
    private static let pinItem = NSToolbarItem.Identifier("chatPin")

    private(set) var isOpen = false
    private(set) var chat = LiveChatModel()

    /// The window's contents, with the app's models in them; set once at launch.
    @ObservationIgnored var content: (() -> AnyView)?
    @ObservationIgnored private var window: NSPanel?
    /// The chat of a window just closed, for the video page to take back.
    @ObservationIgnored private var returned: LiveChatModel?
    /// The video page whose chat panel was open when the chat was popped out, until something else
    /// is opened or shown there. Closing the window brings the panel back.
    @ObservationIgnored private(set) var panelToRestore: (tab: ObjectIdentifier, videoId: String)?

    /// Not minimised. A chat nobody can see asks YouTube for nothing, as on Android.
    var isOnScreen: Bool { window?.isMiniaturized != true }

    /// Opens with the page's chat, so the messages already there aren't lost.
    func open(taking pageChat: LiveChatModel) {
        guard let content else { return }
        returned = nil
        chat = pageChat
        let panel = window ?? makeWindow()
        window = panel
        let host = NSHostingView(rootView: content())
        // The window's size is yours, not the contents'.
        host.sizingOptions = []
        panel.contentView = host
        isOpen = true
        chat.setVisible(true)
        bringForward()
    }

    func bringForward() {
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
    }

    func reclaim(videoId: String, token: String) -> LiveChatModel? {
        guard let returned, returned.holds(videoId: videoId, token: token) else { return nil }
        self.returned = nil
        return returned
    }

    func restorePanelLater(tab: AppState, videoId: String) {
        panelToRestore = (ObjectIdentifier(tab), videoId)
    }

    /// The page changed, left or opened another panel: closing the window leaves it as it is.
    func forgetPanel(tab: AppState) {
        if panelToRestore?.tab == ObjectIdentifier(tab) { panelToRestore = nil }
    }

    /// True once, for the page that should open its chat panel again.
    func takePanel(tab: AppState, videoId: String) -> Bool {
        guard let panelToRestore, panelToRestore.tab == ObjectIdentifier(tab),
              panelToRestore.videoId == videoId else { return false }
        self.panelToRestore = nil
        return true
    }

    func setTitle(_ title: String, subtitle: String) {
        window?.title = title
        window?.subtitle = subtitle
    }

    /// On top, it floats over other windows and follows onto every desktop and full screen
    /// video. Otherwise it's an ordinary window that comes to where you are when asked for.
    func setOnTop(_ onTop: Bool) {
        showPin(onTop)
        window?.level = onTop ? .floating : .normal
        window?.collectionBehavior = onTop ? [.canJoinAllSpaces, .fullScreenAuxiliary]
            : [.moveToActiveSpace, .fullScreenAuxiliary]
    }

    private func makeWindow() -> NSPanel {
        // Non-activating, so a click on it over another app's full screen doesn't move you away.
        // The content runs under the title bar, which blurs it as macOS does.
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 560),
                            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView,
                                        .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        // A panel would otherwise vanish when you click another app.
        panel.hidesOnDeactivate = false
        panel.tabbingMode = .disallowed
        panel.title = "Live chat"
        panel.titlebarSeparatorStyle = .none
        panel.contentMinSize = NSSize(width: 260, height: 320)
        panel.delegate = self

        // A toolbar, so the title bar gets macOS's own blur.
        let toolbar = NSToolbar(identifier: "liveChat")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        panel.toolbarStyle = .unifiedCompact
        panel.toolbar = toolbar

        if !panel.setFrameUsingName(Self.frameName) { panel.center() }
        panel.setFrameAutosaveName(Self.frameName)
        window = panel
        setOnTop(UserDefaults.standard.bool(forKey: Self.onTopKey))
        return panel
    }

    // MARK: The pin, off until you turn it on, and remembered

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.pinItem]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.flexibleSpace, Self.pinItem]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard identifier == Self.pinItem else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        // A plain icon in the title bar, without the glass a bordered item gets.
        item.isBordered = false
        item.target = self
        item.action = #selector(togglePin)
        show(UserDefaults.standard.bool(forKey: Self.onTopKey), on: item)
        return item
    }

    @objc private func togglePin() {
        let onTop = !UserDefaults.standard.bool(forKey: Self.onTopKey)
        UserDefaults.standard.set(onTop, forKey: Self.onTopKey)
        setOnTop(onTop)
    }

    private func showPin(_ onTop: Bool) {
        guard let item = window?.toolbar?.items.first(where: { $0.itemIdentifier == Self.pinItem }) else { return }
        show(onTop, on: item)
    }

    private func show(_ onTop: Bool, on item: NSToolbarItem) {
        let label = onTop ? "Stop keeping on top" : "Keep on top of other windows"
        item.image = NSImage(systemSymbolName: onTop ? "pin.fill" : "pin", accessibilityDescription: label)
        item.label = label
        item.toolTip = label
    }

    // MARK: NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        guard isOpen else { return }
        chat.setVisible(false)
        returned = chat
        chat = LiveChatModel()
        isOpen = false
        // Takes the view down, so it stops following the player.
        window?.contentView = nil
    }

    func windowDidMiniaturize(_ notification: Notification) { chat.setVisible(false) }

    func windowDidDeminiaturize(_ notification: Notification) { chat.setVisible(true) }
}

/// The chat window's contents.
struct ChatWindowView: View {
    @Environment(PlayerController.self) private var controller
    @AppStorage("liveChatEnabled") private var liveChatEnabled = true

    var body: some View {
        let window = ChatWindow.shared
        let source = controller.chatSource
        Group {
            if let source {
                // A new chat starts at its newest message again.
                LiveChatPanel(chat: window.chat, isReplay: source.isReplay).id(source.token)
            } else if controller.isLoading {
                ProgressView().controlSize(.small)
            } else {
                ContentUnavailableView(controller.requestedID == nil ? "Nothing is playing" : "No chat for this video",
                                       systemImage: "bubble.left.and.bubble.right")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ChatClock(chat: window.chat))
        .onChange(of: source?.token, initial: true) { follow() }
        .onChange(of: controller.isPlaying) {
            window.chat.report(isPlaying: controller.isPlaying, position: controller.currentTime)
        }
        .onChange(of: controller.info?.video.title, initial: true) { name() }
        .onChange(of: source?.isReplay) { name() }
        // Turning "Live chat" off in Settings takes the window with it.
        .onChange(of: liveChatEnabled) { _, enabled in
            if !enabled { window.close() }
        }
    }

    private func follow() {
        let window = ChatWindow.shared
        guard let source = controller.chatSource else { return window.chat.stop() }
        // Does nothing if it's the chat already running.
        window.chat.start(videoId: source.videoId, token: source.token, isReplay: source.isReplay,
                          visible: window.isOnScreen)
        window.chat.setVisible(window.isOnScreen)
        window.chat.report(isPlaying: controller.isPlaying, position: controller.currentTime)
    }

    private func name() {
        ChatWindow.shared.setTitle(controller.chatSource?.isReplay == true ? "Chat replay" : "Live chat",
                                   subtitle: controller.info?.video.title ?? "")
    }
}
