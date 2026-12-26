// Which tab is in front, what starts once, and what closing a tab does to the video (AppTabs.swift,
// compiled here with stand-ins for the rest of the app). Uses invisible windows that never take the
// keyboard. Run from mac/ with `sh scripts/tabs-check/run.sh`.

import AppKit

final class AppState {
    let tabID = UUID()
    weak var videoWindow: NSWindow?
    var openedVideo: String?
    func open(_ video: String) { openedVideo = video }
}
final class PiP { var isPictureInPictureActive = false }
@MainActor final class PlayerController {
    var pageOwner: UUID?
    var loopsCurrentVideo = false
    var pictureInPicture: PiP?
    var openVideoPage: ((String) -> Void)?
    var stops = 0
    func stop() { stops += 1; pageOwner = nil }
}
final class LibraryModel { var data = 0 }
final class DownloadManager {}
@MainActor enum Starts { static var all: [String] = [] }
@MainActor final class NotificationsModel { func keepChecking() async { Starts.all.append("notifications") } }
@MainActor enum WidgetFeed {
    static func keepCurrent(library: LibraryModel, downloads: DownloadManager) async { Starts.all.append("widgets") }
}
@MainActor enum AutoBackup { static func keepRunning(_ library: LibraryModel) async { Starts.all.append("backup") } }
@MainActor final class BreakReminder {
    static let shared = BreakReminder()
    func start() { Starts.all.append("break") }
}
@MainActor enum FullScreenTitleBar { static func start() { Starts.all.append("titlebar") } }
@MainActor enum Recap { static func start(_ data: Int) { Starts.all.append("recap") } }

@MainActor var failures = 0
@MainActor func check(_ name: String, _ passed: Bool) {
    print("\(passed ? "ok  " : "FAIL") \(name)")
    if !passed { failures += 1 }
}

@MainActor func pause() async { try? await Task.sleep(for: .milliseconds(300)) }

@MainActor func window() -> NSWindow {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.alphaValue = 0
    window.ignoresMouseEvents = true
    window.orderBack(nil)
    return window
}

@MainActor func becomeKey(_ window: NSWindow) async {
    NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
    await pause()
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

Task { @MainActor in
    let tabs = AppTabs.shared
    let player = PlayerController()
    for _ in 0..<3 {
        tabs.startServices(library: LibraryModel(), player: player, downloads: DownloadManager(),
                           notifications: NotificationsModel())
    }
    await pause()
    check("each background job starts once", Starts.all.count == 6 && Set(Starts.all).count == 6)
    check("first-run setup is offered once", tabs.takeFirstRun() && !tabs.takeFirstRun())

    let (first, second) = (AppState(), AppState())
    let (one, two) = (window(), window())
    tabs.add(first, window: one)
    one.addTabbedWindow(two, ordered: .above)
    tabs.add(second, window: two)
    await becomeKey(two)
    check("the tab with the keyboard is in front", tabs.front === second)
    await becomeKey(one)
    check("and follows it back", tabs.front === first)

    player.pageOwner = first.tabID
    first.openedVideo = "A video"
    await becomeKey(two)
    check("playback stays with the tab that has the video", tabs.playbackTab === first)
    two.close()
    await pause()
    check("closing another tab leaves the video", player.stops == 0 && tabs.front === first)

    let third = AppState()
    let three = window()
    one.addTabbedWindow(three, ordered: .above)
    tabs.add(third, window: three)
    await becomeKey(three)
    one.close()
    await pause()
    check("closing the video's tab stops it", player.stops == 1)

    player.pageOwner = third.tabID
    third.openedVideo = "Another"
    three.close()
    await pause()
    check("closing the only window leaves it playing", player.stops == 1)

    print(failures == 0 ? "all passed" : "\(failures) FAILED")
    exit(failures == 0 ? 0 : 1)
}
app.run()
