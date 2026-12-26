// A video page laid over the navigation stack: what happens to the title, the toolbar and
// clicks? Runs in an invisible window. Run from mac/ with `sh scripts/layer-probe/run.sh`.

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

@MainActor func report(_ step: String, _ window: NSWindow) {
    print("== \(step)")
    print("  title '\(window.title)'")
    let items = window.toolbar?.items ?? []
    print("  toolbar items \(items.count): " + items.map {
        "[\($0.label) w\(Int($0.view?.frame.width ?? 0)) visible \($0.isVisible)]"
    }.joined(separator: " "))
    for name in ["root", "pushed", "video"] {
        guard let view = Found.views[name] else { continue }
        let frame = view.convert(view.bounds, to: nil)
        print("  \(name): in window \(view.window === window), frame \(NSStringFromRect(frame))")
    }
    guard let content = window.contentView else { return }
    print("  content height \(content.bounds.height), layout height \(window.contentLayoutRect.height)")
    for (spot, y) in [("middle", content.bounds.midY), ("near the top", content.bounds.maxY - 70)] {
        var view = content.hitTest(NSPoint(x: 500, y: y))
        var chain: [String] = []
        while let next = view, chain.count < 6 {
            chain.append(next.identifier?.rawValue ?? String(describing: type(of: next)))
            view = next.superview
        }
        print("  click \(spot): \(chain.joined(separator: " < "))")
    }
}

@MainActor func pause() async {
    try? await Task.sleep(for: .milliseconds(900))
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
/// Hides what was in the title bar before the video opened, leaving the sidebar's own.
@MainActor func hide(_ before: Set<String>, _ window: NSWindow) {
    for item in window.toolbar?.items ?? [] {
        let name = item.itemIdentifier.rawValue
        if before.contains(name), !name.localizedCaseInsensitiveContains("sidebar"),
           !name.localizedCaseInsensitiveContains("separator") {
            item.isHidden = true
        }
    }
    window.title = "forced title"
}

@MainActor func list(_ window: NSWindow) {
    for item in window.toolbar?.items ?? [] {
        print("    \(item.itemIdentifier.rawValue) | \(type(of: item)) | hidden \(item.isHidden)")
    }
    print("    subtitle '\(window.subtitle)'")
}

Task { @MainActor in
    for pushed in [false, true] {
        print("######## hiding the page's title bar items, pushed page: \(pushed)")
        Found.views = [:]
        let model = Model()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                              styleMask: [.titled, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Harness(model: model, ownStack: false))
        window.orderFrontRegardless()
        await pause()
        if pushed { model.numbers = [1]; await pause() }
        report("before the video", window)
        list(window)
        let before = Set(window.toolbar?.items.map(\.itemIdentifier.rawValue) ?? [])
        model.layer = true
        await pause()
        report("video open", window)
        list(window)
        hide(before, window)
        await pause()
        report("page's items hidden", window)
        list(window)
        model.tick += 1
        await pause()
        report("after the page underneath changed", window)
        list(window)
        window.setContentSize(NSSize(width: 1000, height: 700))
        await pause()
        report("after a resize", window)
        list(window)
        for item in window.toolbar?.items ?? [] { item.isHidden = false }
        model.layer = false
        await pause()
        report("video closed", window)
        list(window)
        window.close()
    }
    exit(0)
}
app.run()
