import SwiftUI
import AppKit

/// Android opens YouTube links tapped or shared in other apps. A Mac only gives web links to the
/// default browser, so Flow takes them three other ways: the "Open in Flow" service on a
/// right-clicked link, dropping a link on the window, and File > Open Link from Clipboard.
/// Each goes through Search, which already reads links the way Android does.
@MainActor
final class LinkOpener: NSObject {
    static let shared = LinkOpener()

    private var appState: AppState?
    /// A link that arrived before the window was up.
    private var waiting: String?

    func attach(_ state: AppState) {
        appState = state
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
            if case .search = await SharedEngine.submission(link) {
                NSSound.beep()
                return
            }
            appState.setVideoFullscreen(false)
            appState.isTheaterMode = false
            appState.selectedSection = .search
            appState.pendingSearch = link
        }
    }

    func openClipboard() {
        if let text = NSPasteboard.general.string(forType: .string) { open(text) } else { NSSound.beep() }
    }

    /// The "Open in Flow" service, named in FlowMac-Info.plist.
    @objc func openLink(_ pasteboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>?) {
        if let text = pasteboard.string(forType: .string) ?? pasteboard.string(forType: .URL) { open(text) }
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
