// A video page laid over the navigation stack: the app's own TitleBarCover has to swap the
// title bar and give it back, and clicks and the page behind must survive. Runs in an invisible
// window. Run from mac/ with `sh scripts/layer-check/run.sh`.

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
    var layer = false
    var tick = 0
}

struct Page: View {
    let name: String
    let button: String

    var body: some View {
        ScrollView {
            Mark(name: name).frame(height: 900)
        }
        .navigationTitle(name)
        .toolbar {
            ToolbarItem { Button(button) {} }
        }
    }
}

struct Root: View {
    let model: Model
    @State private var query = ""

    var body: some View {
        Page(name: "root", button: "R\(model.tick)")
            .searchable(text: $query, placement: .toolbar)
            .navigationSubtitle("tick \(model.tick)")
    }
}

struct Layer: View {
    let ownStack: Bool

    var body: some View {
        Group {
            if ownStack {
                NavigationStack { Page(name: "video", button: "VideoVideoVideoVideo") }
            } else {
                Page(name: "video", button: "VideoVideoVideoVideo")
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

struct Harness: View {
    @Bindable var model: Model
    let ownStack: Bool
    @State private var detail = CGSize.zero

    var body: some View {
        NavigationSplitView {
            List(["library"], id: \.self) { Text($0) }.navigationSplitViewColumnWidth(200)
        } detail: {
            NavigationStack(path: $model.numbers) {
                Root(model: model)
                    .navigationDestination(for: Int.self) { _ in Page(name: "pushed", button: "PushedPushed") }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { detail = $0 }
        }
        .overDetail(detail) {
            Color.clear.allowsHitTesting(false).overlay { if model.layer { Layer(ownStack: ownStack) } }
        }
    }
}

@MainActor var failures = 0

@MainActor func check(_ name: String, _ passed: Bool) {
    print("\(passed ? "ok  " : "FAIL") \(name)")
    if !passed { failures += 1 }
}

@MainActor func pause() async {
    try? await Task.sleep(for: .milliseconds(900))
}

/// The page's items, without the sidebar's own.
@MainActor func items(_ window: NSWindow) -> [NSToolbarItem] {
    (window.toolbar?.items ?? []).filter {
        let name = $0.itemIdentifier.rawValue.lowercased()
        return !name.contains("sidebar") && !name.contains("separator")
    }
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
        let cover = TitleBarCover()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                              styleMask: [.titled, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Harness(model: model, ownStack: false))
        window.orderFrontRegardless()
        cover.window = window
        await pause()
        if pushed { model.numbers = [1]; await pause() }
        let before = items(window).filter { !$0.isHidden }.count
        let behind = Found.views[page]

        cover.cover()
        model.layer = true
        cover.title = "A video"
        await pause()
        let shown = items(window).filter { !$0.isHidden }.count
        check("only the video's own item is in the title bar (\(shown) shown)", shown == 1)
        check("the title is the video's ('\(window.title)')", window.title == "A video")
        check("clicks go to the video", clicked(window) == "video")
        check("the page behind stays in the window", behind?.window === window)

        model.tick += 1
        window.setContentSize(NSSize(width: 1000, height: 700))
        await pause()
        check("still so after the page changes and the window resizes",
              items(window).filter { !$0.isHidden }.count == 1 && window.title == "A video" && window.subtitle.isEmpty)

        cover.uncover()
        model.layer = false
        await pause()
        let after = items(window).filter { !$0.isHidden }.count
        check("the page's items come back (\(after) of \(before))", after == before)
        check("so does its title ('\(window.title)')", window.title == page)
        check("clicks go to the page", clicked(window) == page)
        check("it is the same page, not a blank one", behind?.window === window && !behind!.bounds.isEmpty)

        // A page opened from the video: the stack moves on under it, then the video goes.
        cover.cover()
        model.layer = true
        cover.title = "A video"
        await pause()
        model.numbers.append(2)
        await pause()
        cover.uncover()
        model.layer = false
        await pause()
        check("a page opened from the video has its own title ('\(window.title)')", window.title == "pushed")
        check("and its items are all shown", items(window).allSatisfy { !$0.isHidden })
        window.close()
    }
    print(failures == 0 ? "all passed" : "\(failures) FAILED")
    exit(failures == 0 ? 0 : 1)
}
app.run()
