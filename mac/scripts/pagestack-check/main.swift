// Does `PageStack` behave like the ordinary stack? Runs both in an invisible window, without
// taking the screen. Run from mac/ with `sh scripts/pagestack-check/run.sh`.
//
// "plain" is an ordinary NavigationStack, as with the trial off. "stack" is PageStack.
// Red is the first page, green an opened one (4 is a List), blue a video page, and yellow the
// stand-in for the mini player, which shows while no video page is on screen.

import AppKit
import Observation
import SwiftUI

/// Just what PageStack uses of the app's state, plus the sidebar's choice and the video pages.
@Observable final class AppState {
    var path = NavigationPath()
    var section: String? = "library"
    var visible: Set<UUID> = []
    var isSliding = false
}

@MainActor enum Seen {
    static var pages: [Int] = []
}

/// Tells the app it's on screen the way `VideoDetailView` does.
struct VideoStandIn: View {
    let state: AppState
    @State private var id = UUID()
    @State private var depth = Int.max

    var body: some View {
        Color.blue
            .navigationTitle("Page 5")
            .onAppear {
                Seen.pages.append(5)
                state.visible.insert(id)
                depth = state.path.count
            }
            .onChange(of: state.path.count) { _, count in if count < depth { state.visible.remove(id) } }
            .onDisappear { state.visible.remove(id) }
    }
}

struct Destinations: ViewModifier {
    let state: AppState

    func body(content: Content) -> some View {
        content.navigationDestination(for: Int.self) { number in
            if number == 5 {
                VideoStandIn(state: state)
            } else if number == 4 {
                List(0..<60, id: \.self) { _ in
                    Color.green.frame(height: 40).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Color.green)
                .navigationTitle("Page 4")
                .onAppear { Seen.pages.append(4) }
            } else {
                Color.green
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .navigationTitle("Page \(number)")
                    .onAppear { Seen.pages.append(number) }
            }
        }
    }
}

struct Root: View {
    /// What a click anywhere opens, like one of Library's rows.
    let link: Int

    var body: some View {
        ScrollView {
            NavigationLink(value: link) {
                Color.red.frame(maxWidth: .infinity).frame(height: 2000).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .pageChrome { $0.navigationTitle("First") }
    }
}

/// An AppKit view, as the mini player's picture is.
struct Yellow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.systemYellow.cgColor
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

/// Laid out as `ContentView` is: a sidebar, a detail stack that a new section resets, and the
/// mini player over it.
struct Harness: View {
    @Bindable var state: AppState
    let usesPageStack: Bool
    let link: Int

    var body: some View {
        NavigationSplitView {
            List(["home", "library"], id: \.self, selection: $state.section) { Text($0) }
                .navigationSplitViewColumnWidth(200)
        } detail: {
            Group {
                if usesPageStack && state.section == "library" {
                    PageStack(navigation: state, destinations: Destinations(state: state)) { Root(link: link) }
                } else {
                    NavigationStack(path: $state.path) { Root(link: link).modifier(Destinations(state: state)) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(state.section)
            .onChange(of: state.section) { state.path = NavigationPath() }
            .overlay {
                if state.visible.isEmpty {
                    GeometryReader { container in
                        Yellow().frame(width: 160, height: 90)
                            .position(x: container.size.width - 96, y: container.size.height - 61)
                    }
                }
            }
        }
    }
}

/// The colour at a point of the window, measured from its top left corner.
@MainActor func colour(_ window: NSWindow, _ point: (NSSize) -> CGPoint) -> String {
    guard let view = window.contentView,
          let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return "?" }
    view.cacheDisplay(in: view.bounds, to: image)
    let at = point(view.bounds.size)
    let scale = CGFloat(image.pixelsWide) / view.bounds.width
    guard let colour = image.colorAt(x: Int(at.x * scale), y: Int(at.y * scale))?
        .usingColorSpace(.sRGB) else { return "?" }
    let (r, g, b) = (colour.redComponent, colour.greenComponent, colour.blueComponent)
    if r > 0.7 && g > 0.6 && b < 0.4 { return "yellow" }
    if r > 0.7 && g < 0.5 { return "red" }
    if g > 0.5 && r < 0.5 && b < 0.6 { return "green" }
    if b > 0.7 && r < 0.5 { return "blue" }
    return "blank"
}

@MainActor func pause() async {
    try? await Task.sleep(for: .milliseconds(700))
}

@MainActor func click(_ window: NSWindow) {
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
        guard let event = NSEvent.mouseEvent(
            with: type, location: NSPoint(x: 450, y: 300), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
        window.sendEvent(event)
    }
}

@MainActor func check(_ name: String, usesPageStack: Bool, link: Int) async -> Int {
    let state = AppState()
    let host = NSHostingView(rootView: Harness(state: state, usesPageStack: usesPageStack, link: link))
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
    /// `video` is whether a video page should be on screen.
    func expect(_ step: String, title: String, middle: String, video: Bool = false) {
        let seenMiddle = colour(window) { CGPoint(x: 200 + ($0.width - 200) / 3, y: $0.height / 2) }
        let corner = colour(window) { CGPoint(x: $0.width - 96, y: $0.height - 61) }
        let wanted = video ? "blue" : "yellow"
        let ok = window.title == title && seenMiddle == middle && corner == wanted
            && state.visible.count == (video ? 1 : 0)
        if !ok { failures += 1 }
        print("\(ok ? "PASS" : "FAIL") \(name): \(step) (title \"\(window.title)\", middle \(seenMiddle), "
              + "corner \(corner), video pages \(state.visible.count), path \(state.path.count))")
    }
    func swipeBack(_ count: Int) async {
        state.isSliding = true
        await pause()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            state.path.removeLast(count)
            state.isSliding = false
        }
        await pause()
    }

    expect("first page", title: "First", middle: "red")
    for round in 1...2 {
        click(window)
        await pause()
        if link == 5 {
            expect("click a video, round \(round)", title: "Page 5", middle: "blue", video: true)
            await swipeBack(1)
            expect("swipe back from it, round \(round)", title: "First", middle: "red")
            continue
        }
        expect("click a link, round \(round)", title: "Page \(link)", middle: "green")
        state.path.append(5)
        await pause()
        expect("open a video from there, round \(round)", title: "Page 5", middle: "blue", video: true)
        await swipeBack(1)
        expect("back from the video, round \(round)", title: "Page \(link)", middle: "green")
        state.path.append(5)
        await pause()
        state.path.append(5)
        await pause()
        await swipeBack(2)
        expect("leave two videos at once, round \(round)", title: "Page \(link)", middle: "green")
        window.setContentSize(NSSize(width: 640, height: 420))
        await pause()
        expect("smaller window, round \(round)", title: "Page \(link)", middle: "green")
        window.setContentSize(NSSize(width: 800, height: 600))
        await pause()
        await swipeBack(1)
        expect("back to the first page, round \(round)", title: "First", middle: "red")
    }
    // Leaving the section with a video open.
    state.path.append(5)
    await pause()
    state.section = "home"
    await pause()
    expect("change section from a video", title: "First", middle: "red")
    state.section = "library"
    await pause()
    expect("and back", title: "First", middle: "red")

    window.orderOut(nil)
    return failures
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    var plain = 0, stack = 0
    for link in [4, 1, 5] {
        plain += await check("plain \(link)", usesPageStack: false, link: link)
        stack += await check("stack \(link)", usesPageStack: true, link: link)
    }
    print("plain failures: \(plain), stack failures: \(stack)")
    exit(stack == 0 ? 0 : 1)
}
app.run()
