// Is the mini player drawn over an opened page? Tries several ways of laying it over the stack,
// in an invisible window, without taking the screen. Run from mac/ with
// `sh scripts/pagestack-check/run.sh`.
//
// Yellow is the stand-in for the mini player. For each step it says whether a click there would
// reach it ("on top") and what colour is drawn there.

import AppKit
import SwiftUI

enum Layout: String, CaseIterable {
    case overlay   // as ContentView does it now
    case zstack    // beside the stack, with a higher zIndex
    case grouped   // the stack made into one group, then overlaid
    case split     // over the whole split view
    case pages     // on every page itself
}

final class YellowView: NSView {}

struct Yellow: NSViewRepresentable {
    func makeNSView(context: Context) -> YellowView {
        let view = YellowView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.systemYellow.cgColor
        return view
    }

    func updateNSView(_ view: YellowView, context: Context) {}
}

struct Player: View {
    var body: some View {
        GeometryReader { container in
            Yellow().frame(width: 160, height: 90)
                .position(x: container.size.width - 96, y: container.size.height - 61)
        }
    }
}

@Observable final class State_ {
    var path: [Int] = []
}

struct Page: View {
    let number: Int
    let layout: Layout

    var body: some View {
        Group {
            if number == 4 {
                List(0..<60, id: \.self) { _ in
                    Color.green.frame(height: 40).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
                }
                .listStyle(.plain)
                .background(Color.green)
            } else {
                (number == 0 ? Color.red : Color.green).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay { if layout == .pages { Player() } }
    }
}

struct Harness: View {
    @Bindable var state: State_
    let layout: Layout

    private var stack: some View {
        NavigationStack(path: $state.path) {
            Page(number: 0, layout: layout)
                .navigationDestination(for: Int.self) { Page(number: $0, layout: layout) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var body: some View {
        let split = NavigationSplitView {
            List(["library"], id: \.self) { Text($0) }
                .navigationSplitViewColumnWidth(200)
        } detail: {
            switch layout {
            case .overlay: stack.id("library").overlay { Player() }
            case .zstack: ZStack { stack.zIndex(0); Player().zIndex(1) }
            case .grouped: stack.compositingGroup().overlay { Player() }
            case .split, .pages: stack
            }
        }
        split.overlay { if layout == .split { Player() } }
    }
}

@MainActor func colour(_ view: NSView, _ at: CGPoint) -> String {
    guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return "?" }
    view.cacheDisplay(in: view.bounds, to: image)
    let scale = CGFloat(image.pixelsWide) / view.bounds.width
    guard let colour = image.colorAt(x: Int(at.x * scale), y: Int(at.y * scale))?
        .usingColorSpace(.sRGB) else { return "?" }
    let (r, g, b) = (colour.redComponent, colour.greenComponent, colour.blueComponent)
    if r > 0.7 && g > 0.6 && b < 0.4 { return "yellow" }
    if r > 0.7 && g < 0.5 { return "red" }
    if g > 0.5 && r < 0.5 && b < 0.6 { return "green" }
    return "blank"
}

@MainActor func pause() async {
    try? await Task.sleep(for: .milliseconds(700))
}

@MainActor func check(_ layout: Layout) async {
    let state = State_()
    let host = NSHostingView(rootView: Harness(state: state, layout: layout))
    host.sceneBridgingOptions = [.all]
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.alphaValue = 0
    window.contentView = host
    window.orderFrontRegardless()
    await pause()

    func report(_ step: String) {
        // The corner, measured from the top left for the picture and from the bottom for the click.
        let size = host.bounds.size
        let picture = CGPoint(x: size.width - 96, y: size.height - 61)
        let click = NSPoint(x: size.width - 96, y: host.isFlipped ? size.height - 61 : 61)
        let hit = host.hitTest(host.superview.map { host.convert(click, to: $0) } ?? click)
        print("\(layout.rawValue): \(step): on top \(hit is YellowView), drawn \(colour(host, picture))"
              + " (hit \(hit.map { String(describing: type(of: $0)) } ?? "nothing"))")
    }

    report("first page")
    for number in [1, 4] {
        state.path = [number]
        await pause()
        report("page \(number) open")
        state.path = [number, 1]
        await pause()
        report("two deep from \(number)")
        state.path = []
        await pause()
        report("back to first after \(number)")
    }
    window.orderOut(nil)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    for layout in Layout.allCases { await check(layout) }
    exit(0)
}
app.run()
