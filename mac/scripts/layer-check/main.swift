// The app's own page stack (PageStack.swift) and the title bar: only the page on top has the title,
// buttons, search field and clicks; pages underneath are kept as they were; a swipe shows the real
// page behind; and a video laid over it all takes the title bar and gives it back. Runs in an
// invisible window. Run from mac/ with `sh scripts/layer-check/run.sh`.

import AppKit
import SwiftUI

final class Marker: NSView {}

@MainActor enum Found {
    static var views: [String: Marker] = [:]
}

struct Mark: NSViewRepresentable {
    let name: String

    func makeNSView(context: Context) -> Marker {
        let view = Marker()
        view.identifier = NSUserInterfaceItemIdentifier(name)
        Found.views[name] = view
        return view
    }

    func updateNSView(_ view: Marker, context: Context) {}
}

@Observable final class Model {
    var path = PagePath()
    var video: String?
    var swipe: CGFloat?
    var tick = 0
    var sidebar = NavigationSplitViewVisibility.all
}

/// A page in one flat colour, so what's drawn can be told apart: the first is red, the rest green.
struct Page: View {
    let name: String
    let model: Model
    @State private var query = ""

    var body: some View {
        ZStack {
            name == "root" ? Color.red : Color.green
            Mark(name: name)
        }
        .pageTitle(name)
        .pageSearch(text: $query, prompt: "Search \(name)")
        .pageToolbar {
            Button("R\(model.tick)") {}
        }
    }
}

struct Harness: View {
    @Bindable var model: Model
    @State private var detail = CGSize.zero

    var body: some View {
        NavigationSplitView(columnVisibility: $model.sidebar) {
            List(["library"], id: \.self) { Text($0) }.navigationSplitViewColumnWidth(200)
        } detail: {
            PageStack(path: model.path, swipe: model.swipe, coveringTitle: model.video,
                      back: { model.path.removeLast() }) {
                Page(name: "root", model: model)
            } page: { value in
                if let number = value.base as? Int { Page(name: "page\(number)", model: model) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { detail = $0 }
        }
        .overDetail(detail) {
            Color.clear.allowsHitTesting(false)
                .overlay { if model.video != nil { ZStack { Color.black; Mark(name: "video") } } }
        }
    }
}

@MainActor var failures = 0

@MainActor func check(_ name: String, _ passed: Bool) {
    print("\(passed ? "ok  " : "FAIL") \(name)")
    if !passed { failures += 1 }
}

@MainActor func pause() async {
    try? await Task.sleep(for: .milliseconds(700))
}

/// What's in the title bar besides the sidebar's own.
@MainActor func items(_ window: NSWindow) -> (searches: [String], buttons: Int) {
    var searches: [String] = []
    var buttons = 0
    for item in window.toolbar?.items ?? [] where !item.isHidden {
        let name = item.itemIdentifier.rawValue.lowercased()
        if name.contains("sidebar") || name.contains("separator") || name.contains("space") { continue }
        var views = item.view.map { [$0] } ?? []
        var field: NSSearchField?
        while let view = views.popLast() {
            if let found = view as? NSSearchField { field = found }
            views.append(contentsOf: view.subviews)
        }
        if let field { searches.append(field.placeholderString ?? "") } else { buttons += 1 }
    }
    return (searches, buttons)
}

/// The colour at a point of the window's content, counted from its top left.
@MainActor func colour(_ view: NSView, _ at: CGPoint) -> String {
    guard let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return "?" }
    view.cacheDisplay(in: view.bounds, to: image)
    let scale = CGFloat(image.pixelsWide) / view.bounds.width
    guard let colour = image.colorAt(x: Int(at.x * scale), y: Int(at.y * scale))?
        .usingColorSpace(.sRGB) else { return "?" }
    let (r, g) = (colour.redComponent, colour.greenComponent)
    if r > 0.7 && g < 0.5 { return "red" }
    if g > 0.5 && r < 0.5 { return "green" }
    return "other"
}

@MainActor func clicked(_ window: NSWindow) -> String {
    var view = window.contentView?.hitTest(NSPoint(x: 600, y: window.contentView!.bounds.midY))
    while let next = view {
        if let name = next.identifier?.rawValue, name.hasPrefix("page") || ["root", "video"].contains(name) {
            return name
        }
        view = next.superview
    }
    return "nothing"
}

@MainActor func expect(_ step: String, _ window: NSWindow, title: String, top: String, back: Bool) async {
    await pause()
    let bar = items(window)
    print("-- \(step): '\(window.title)' searches \(bar.searches) buttons \(bar.buttons)")
    check("\(step): title", window.title == title)
    check("\(step): one search field, the top page's", bar.searches == (top.isEmpty ? [] : ["Search \(top)"]))
    check("\(step): buttons", bar.buttons == (top.isEmpty ? 0 : back ? 2 : 1))
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    let model = Model()
    let host = NSHostingView(rootView: Harness(model: model))
    host.sceneBridgingOptions = [.all]
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 600),
                          styleMask: [.titled, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
    window.alphaValue = 0
    window.ignoresMouseEvents = true
    window.isReleasedWhenClosed = false
    window.contentView = host
    window.orderFrontRegardless()
    // Points well inside the detail column, by its left edge and towards its right.
    let left = CGPoint(x: 260, y: 300)
    let right = CGPoint(x: 800, y: 300)

    await expect("first page", window, title: "root", top: "root", back: false)
    let root = Found.views["root"]
    model.path.append(1)
    await expect("a page opened", window, title: "page1", top: "page1", back: true)
    check("clicks go to the top page", clicked(window) == "page1")
    check("only the top page is drawn", colour(host, left) == "green")

    model.swipe = 300
    await pause()
    check("swiping shows the page behind", colour(host, left) == "red")
    check("the top page is still there beside it", colour(host, right) == "green")
    model.swipe = nil
    await pause()
    check("swipe let go: covered again", colour(host, left) == "green")

    model.video = "A video"
    await expect("a video over it", window, title: "A video", top: "", back: false)
    check("clicks go to the video", clicked(window) == "video")
    model.video = nil
    await expect("video gone", window, title: "page1", top: "page1", back: true)

    model.sidebar = .detailOnly
    await expect("sidebar hidden", window, title: "page1", top: "page1", back: true)
    model.sidebar = .all
    await expect("sidebar shown", window, title: "page1", top: "page1", back: true)

    model.path.removeLast()
    await expect("back", window, title: "root", top: "root", back: false)
    check("clicks go to the first page", clicked(window) == "root")
    check("it is the same page, not a new one", Found.views["root"] === root && root?.window === window)

    for number in 1...7 {
        model.path.append(number)
        await pause()
    }
    await expect("seven deep", window, title: "page7", top: "page7", back: true)
    check("the fifth from the top is kept", Found.views["page3"]?.window === window)
    check("older ones are let go", Found.views["page2"]?.window == nil)
    check("the first page is always kept", root?.window === window)
    model.path = PagePath()
    await expect("back to the start", window, title: "root", top: "root", back: false)

    print(failures == 0 ? "all passed" : "\(failures) FAILED")
    exit(failures == 0 ? 0 : 1)
}
app.run()
