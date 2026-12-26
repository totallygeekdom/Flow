// A video page laid over the navigation stack, and the title bar while it is: the pages' own
// helpers (CoveredPage.swift) have to hand it over and back without flicker, also when the sidebar
// is hidden or shown, and clicks and the page behind must survive. Every value the title bar takes
// is recorded. Runs in an invisible window. Run from mac/ with `sh scripts/layer-check/run.sh`.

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
    var numbers: [Int] = []
    var video: String?
    var tick = 0
    var sidebar = NavigationSplitViewVisibility.all
}

struct Page: View {
    let name: String
    let model: Model
    @State private var query = ""

    var body: some View {
        ScrollView {
            Mark(name: name).frame(height: 900)
        }
        .pageTitle(name)
        .searchable(text: $query, placement: .toolbar)
        .pageToolbar {
            Button("R\(model.tick)") {}
        }
    }
}

struct Layer: View {
    var body: some View {
        ScrollView {
            Mark(name: "video").frame(height: 900)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            ToolbarItem(placement: .navigation) { Button("Back") {} }
        }
    }
}

/// What `SwipeBackPage` does for the app's pushed pages.
struct Pushed: ViewModifier {
    let model: Model

    func body(content: Content) -> some View {
        content
            .navigationBarBackButtonHidden(model.video != nil)
            .covered { model.video }
    }
}

struct Harness: View {
    @Bindable var model: Model
    @State private var detail = CGSize.zero

    var body: some View {
        NavigationSplitView(columnVisibility: $model.sidebar) {
            List(["library"], id: \.self) { Text($0) }.navigationSplitViewColumnWidth(200)
        } detail: {
            NavigationStack(path: $model.numbers) {
                Page(name: "root", model: model)
                    .covered { model.video }
                    .navigationDestination(for: Int.self) { _ in
                        Page(name: "pushed", model: model).modifier(Pushed(model: model))
                    }
            }
            .background { SearchFieldCover(covered: model.video != nil) }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { detail = $0 }
        }
        .overDetail(detail) {
            Color.clear.allowsHitTesting(false).overlay { if model.video != nil { Layer() } }
        }
    }
}

@MainActor var failures = 0

@MainActor func check(_ name: String, _ passed: Bool) {
    print("\(passed ? "ok  " : "FAIL") \(name)")
    if !passed { failures += 1 }
}

/// The title bar as it is now: the title, and what's showing besides the sidebar's own.
@MainActor func titleBar(_ window: NSWindow) -> String {
    let items = (window.toolbar?.items ?? []).filter {
        let name = $0.itemIdentifier.rawValue.lowercased()
        return !$0.isHidden && !name.contains("sidebar") && !name.contains("separator")
            && !name.contains("space")
    }
    let kinds = items.map { $0 is NSSearchToolbarItem ? "search" : "button\(Int($0.view?.frame.width ?? 0))" }
    return "'\(window.title)' [\(kinds.joined(separator: " "))]"
}

/// Why a search field is still there: every toolbar item, and what the cover saw of them.
@MainActor func explain(_ window: NSWindow) {
    var views = [window.contentView!]
    while let view = views.popLast() {
        if let cover = view as? SearchFieldCover.Watcher {
            let put = cover.putAway.map { "\(Unmanaged.passUnretained($0).toOpaque())" }
            print("   cover: covered \(cover.covered), in this window \(cover.window === window), put away \(put)")
        }
        views.append(contentsOf: view.subviews)
    }
    print("   toolbar \(window.toolbar.map { "\(Unmanaged.passUnretained($0).toOpaque())" } ?? "none")")
    for item in window.toolbar?.items ?? [] {
        print("   item \(Unmanaged.passUnretained(item).toOpaque()) \(type(of: item)) '\(item.itemIdentifier.rawValue)' "
            + "hidden \(item.isHidden) visible \(item.isVisible)")
    }
}

/// Does `change`, then watches the title bar for a second and returns each state it passed through.
@MainActor func watch(_ name: String, _ window: NSWindow, _ change: () -> Void) async -> [String] {
    var seen = [titleBar(window)]
    change()
    for _ in 0..<125 {
        try? await Task.sleep(for: .milliseconds(8))
        let now = titleBar(window)
        if now != seen.last { seen.append(now) }
    }
    print("-- \(name): \(seen.joined(separator: " > "))")
    return seen
}

/// The titles in turn, without repeats: more than two, or one coming back, is a flicker.
func titles(_ states: [String]) -> [String] {
    states.map { String($0.prefix(while: { $0 != "[" })) }.reduce(into: []) { if $0.last != $1 { $0.append($1) } }
}

@MainActor func clicked(_ window: NSWindow) -> String {
    var view = window.contentView?.hitTest(NSPoint(x: 500, y: window.contentView!.bounds.midY))
    while let next = view {
        if let name = next.identifier?.rawValue, ["root", "pushed", "video"].contains(name) { return name }
        view = next.superview
    }
    return "nothing"
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    for pushed in [false, true] {
        let page = pushed ? "pushed" : "root"
        print("== video opened over the \(page) page")
        Found.views = [:]
        let model = Model()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                              styleMask: [.titled, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Harness(model: model))
        window.orderFrontRegardless()
        _ = await watch("first", window) {}
        if pushed { _ = await watch("push", window) { model.numbers = [1] } }
        let behind = Found.views[page]
        let plain = titleBar(window)

        for (step, change) in [("sidebar hidden, no video", { model.sidebar = .detailOnly }),
                               ("sidebar shown, no video", { model.sidebar = .all })] {
            let states = await watch(step, window, change)
            check("\(step): the title holds", titles(states).count == 1)
        }

        var states = await watch("video opens", window) { model.video = "A video" }
        check("opening changes the title once", titles(states) == ["'\(page)' ", "'A video' "])
        check("the page's button and search field are gone", !states.last!.contains("search"))
        if states.last!.contains("search") {
            explain(window)
            // Does hiding it now, by hand, stick?
            for item in window.toolbar?.items ?? [] where item is NSSearchToolbarItem { item.isHidden = true }
            print("   hidden by hand: \(titleBar(window))")
            try? await Task.sleep(for: .seconds(1))
            print("   a second later: \(titleBar(window))")
            explain(window)
        }
        check("clicks go to the video", clicked(window) == "video")
        check("the page behind stays in the window", behind?.window === window)

        for (step, change) in [("page underneath changes", { model.tick += 1 }),
                               ("window resized", { window.setContentSize(NSSize(width: 1000, height: 700)) }),
                               ("sidebar hidden, video open", { model.sidebar = .detailOnly }),
                               ("sidebar shown, video open", { model.sidebar = .all })] {
            let before = titleBar(window)
            states = await watch(step, window, change)
            check("\(step): the title holds", titles(states) == titles([before]))
            check("\(step): the title bar ends as it was", states.last == before)
        }

        states = await watch("video closes", window) { model.video = nil }
        check("closing changes the title once", titles(states) == ["'A video' ", "'\(page)' "])
        check("the page's items are back", states.last!.contains("search"))
        print("   before the video: \(plain)")
        check("clicks go to the page", clicked(window) == page)
        check("it is the same page, not a blank one", behind?.window === window && !behind!.bounds.isEmpty)

        _ = await watch("video opens again", window) { model.video = "A video" }
        _ = await watch("a page opened from the video", window) { model.numbers.append(2) }
        states = await watch("the video leaves", window) { model.video = nil }
        check("a page opened from the video ends with its own title", titles(states).last == "'pushed' ")
        window.close()
    }
    print(failures == 0 ? "all passed" : "\(failures) FAILED")
    exit(failures == 0 ? 0 : 1)
}
app.run()
