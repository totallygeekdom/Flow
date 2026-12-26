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
                Page(name: "root", button: "R")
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
Task { @MainActor in
    for ownStack in [false, true] {
        print("######## layer with its own stack: \(ownStack)")
        Found.views = [:]
        let model = Model()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                              styleMask: [.titled, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Harness(model: model, ownStack: ownStack))
        window.orderFrontRegardless()
        await pause()
        report("first page only", window)
        model.layer = true
        await pause()
        report("video over the first page", window)
        model.layer = false
        await pause()
        report("video closed", window)
        model.numbers = [1]
        await pause()
        report("a page pushed", window)
        model.layer = true
        await pause()
        report("video over the pushed page", window)
        model.layer = false
        await pause()
        report("video closed again", window)
        window.close()
    }
    exit(0)
}
app.run()
