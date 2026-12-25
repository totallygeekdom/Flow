// Does `PageStack` really open pages? Runs it in an invisible window, without taking the screen.
// Run from mac/ with `sh scripts/pagestack-check/run.sh`.
//
// "plain" is an ordinary NavigationStack, to show the check itself works. "stack" is PageStack.

import AppKit
import Observation
import SwiftUI

/// Just what PageStack uses of the app's state, and the sidebar's choice.
@Observable final class AppState {
    var path = NavigationPath()
    var section: String? = "library"
    var isSliding = false
}

@MainActor enum Seen {
    static var pages: [Int] = []
}

struct Destinations: ViewModifier {
    func body(content: Content) -> some View {
        content.navigationDestination(for: Int.self) { number in
            Color.green
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle("Page \(number)")
                .onAppear { Seen.pages.append(number) }
        }
    }
}

struct Root: View {
    var body: some View {
        // The whole page is one link, like Library's rows, so a click anywhere opens page 9.
        ScrollView {
            NavigationLink(value: 9) {
                Color.red.frame(maxWidth: .infinity).frame(height: 2000).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .pageChrome { $0.navigationTitle("First") }
    }
}

/// Laid out as `ContentView` is: a sidebar, and a detail stack that a new section resets.
struct Harness: View {
    @Bindable var state: AppState
    let usesPageStack: Bool

    var body: some View {
        NavigationSplitView {
            List(["home", "library"], id: \.self, selection: $state.section) { Text($0) }
                .navigationSplitViewColumnWidth(200)
        } detail: {
            Group {
                if usesPageStack && state.section == "library" {
                    PageStack(navigation: state, destinations: Destinations()) { Root() }
                } else {
                    NavigationStack(path: $state.path) { Root().modifier(Destinations()) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(state.section)
            .onChange(of: state.section) { state.path = NavigationPath() }
        }
    }
}

/// The colour in the middle of the detail side: red is the first page, green an opened one.
@MainActor func middle(_ window: NSWindow) -> String {
    guard let view = window.contentView,
          let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return "?" }
    view.cacheDisplay(in: view.bounds, to: image)
    guard let colour = image.colorAt(x: image.pixelsWide * 5 / 8, y: image.pixelsHigh / 2)?
        .usingColorSpace(.sRGB) else { return "?" }
    if colour.redComponent > 0.7 && colour.greenComponent < 0.5 { return "red" }
    if colour.greenComponent > 0.5 && colour.redComponent < 0.5 { return "green" }
    return "blank"
}

@MainActor func pause() async {
    try? await Task.sleep(for: .milliseconds(700))
}

@MainActor func click(_ window: NSWindow) {
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        guard let event = NSEvent.mouseEvent(
            with: type, location: NSPoint(x: 500, y: 300), modifierFlags: [],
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
        print("\(ok ? "PASS" : "FAIL") \(name): \(step) (page seen \(opened), title \"\(window.title)\", "
              + "middle \(middle(window)), path \(state.path.count))")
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
    for round in 1...3 {
        Seen.pages = []
        click(window)
        await pause()
        expect("click a link, round \(round)", page: 9, title: "Page 9")
        state.isSliding = true
        await pause()
        var swipe = Transaction()
        swipe.disablesAnimations = true
        withTransaction(swipe) {
            state.path.removeLast(state.path.count)
            state.isSliding = false
        }
        await pause()
        expect("swipe back from the link, round \(round)", page: nil, title: "First")
    }
    state.section = "home"
    await pause()
    state.section = "library"
    await pause()
    Seen.pages = []
    click(window)
    await pause()
    expect("click after changing section", page: 9, title: "Page 9")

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
