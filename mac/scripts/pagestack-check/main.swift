// Does `PageStack` really open pages? Runs it in an invisible window, without taking the screen.
// Run from mac/ with `sh scripts/pagestack-check/run.sh`.
//
// "plain" is an ordinary NavigationStack, to show the check itself works. "stack" is PageStack.

import AppKit
import Observation
import SwiftUI

/// Just what PageStack uses of the app's state.
@Observable final class AppState {
    var path = NavigationPath()
    var isSliding = false
}

@MainActor enum Seen {
    static var pages: [Int] = []
}

struct Destinations: ViewModifier {
    func body(content: Content) -> some View {
        content.navigationDestination(for: Int.self) { number in
            Text("Page \(number)")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle("Page \(number)")
                .onAppear { Seen.pages.append(number) }
        }
    }
}

struct Root: View {
    let state: AppState

    var body: some View {
        // The whole page is one button, so a click anywhere opens page 9.
        Button { state.path.append(9) } label: {
            Color.red.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pageChrome { $0.navigationTitle("First") }
    }
}

struct Harness: View {
    @Bindable var state: AppState
    let usesPageStack: Bool

    var body: some View {
        if usesPageStack {
            PageStack(navigation: state, destinations: Destinations()) { Root(state: state) }
        } else {
            NavigationStack(path: $state.path) { Root(state: state).modifier(Destinations()) }
        }
    }
}

@MainActor func pause() async {
    try? await Task.sleep(for: .milliseconds(700))
}

@MainActor func click(_ window: NSWindow) {
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        guard let event = NSEvent.mouseEvent(
            with: type, location: NSPoint(x: 400, y: 250), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
        window.sendEvent(event)
    }
}

@MainActor func check(_ name: String, usesPageStack: Bool) async -> Int {
    let state = AppState()
    let host = NSHostingView(rootView: Harness(state: state, usesPageStack: usesPageStack))
    host.sceneBridgingOptions = [.all]
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.alphaValue = 0
    window.ignoresMouseEvents = true
    window.contentView = host
    window.orderFrontRegardless()
    await pause()

    var failures = 0
    func expect(_ step: String, page: Int?, title: String) {
        let opened = page.map { Seen.pages.contains($0) } ?? true
        let ok = opened && window.title == title
        if !ok { failures += 1 }
        print("\(ok ? "PASS" : "FAIL") \(name): \(step) (page seen \(opened), window title \"\(window.title)\")")
    }

    expect("first page", page: nil, title: "First")
    for round in 1...2 {
        Seen.pages = []
        state.path.append(1)
        await pause()
        expect("open a page, round \(round)", page: 1, title: "Page 1")
        state.path.append(2)
        await pause()
        expect("open a second page, round \(round)", page: 2, title: "Page 2")
        state.path.removeLast()
        await pause()
        expect("back once, round \(round)", page: nil, title: "Page 1")
        state.path.removeLast()
        await pause()
        expect("back to the first page, round \(round)", page: nil, title: "First")
    }
    // What a finished back swipe does: slide, then pop with animations off. Then open again.
    for round in 1...3 {
        Seen.pages = []
        state.path.append(1)
        await pause()
        expect("open before swipe \(round)", page: 1, title: "Page 1")
        state.isSliding = true
        await pause()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            state.path.removeLast()
            state.isSliding = false
        }
        await pause()
        expect("after swipe \(round)", page: nil, title: "First")
    }
    // Settings does this: clear the path and add the sub-page in one go.
    Seen.pages = []
    state.path = NavigationPath()
    state.path.append(3)
    await pause()
    expect("replace the path", page: 3, title: "Page 3")
    state.path = NavigationPath()
    await pause()
    Seen.pages = []
    click(window)
    await pause()
    expect("click on the first page", page: 9, title: "Page 9")

    window.orderOut(nil)
    return failures
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    let plain = await check("plain", usesPageStack: false)
    let stack = await check("stack", usesPageStack: true)
    print("plain failures: \(plain), stack failures: \(stack)")
    exit(stack == 0 ? 0 : 1)
}
app.run()
