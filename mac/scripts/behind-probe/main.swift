// What happens to the page you came from when another is pushed over it? If its view is kept,
// a back swipe could show it without a second stack or a picture. Runs in an invisible window.
// Run from mac/ with `sh scripts/behind-probe/run.sh`.

import AppKit
import SwiftUI

final class Marker: NSView {}

@MainActor enum Found {
    static var root: Marker?
    static var page: Marker?
}

struct Mark: NSViewRepresentable {
    let isRoot: Bool

    func makeNSView(context: Context) -> Marker {
        let view = Marker()
        view.wantsLayer = true
        view.layer?.backgroundColor = (isRoot ? NSColor.systemRed : NSColor.systemGreen).cgColor
        if isRoot { Found.root = view } else { Found.page = view }
        return view
    }

    func updateNSView(_ view: Marker, context: Context) {}
}

@Observable final class Path { var numbers: [Int] = [] }

struct Harness: View {
    @Bindable var path: Path

    var body: some View {
        NavigationSplitView {
            List(["library"], id: \.self) { Text($0) }.navigationSplitViewColumnWidth(200)
        } detail: {
            NavigationStack(path: $path.numbers) {
                Mark(isRoot: true)
                    .navigationDestination(for: Int.self) { _ in Mark(isRoot: false) }
            }
        }
    }
}

@MainActor func chain(_ view: NSView?) {
    var next = view
    var depth = 0
    while let view = next {
        print("    \(depth): \(type(of: view)) hidden \(view.isHidden) alpha \(view.alphaValue) "
              + "frame \(NSStringFromRect(view.frame)) subviews \(view.subviews.count)")
        next = view.superview
        depth += 1
    }
}

@MainActor func report(_ step: String, _ window: NSWindow) {
    print("== \(step)")
    for (name, view) in [("first page", Found.root), ("opened page", Found.page)] {
        guard let view else { print("  \(name): never made"); continue }
        print("  \(name): in window \(view.window === window), hidden \(view.isHiddenOrHasHiddenAncestor), "
              + "size \(NSStringFromSize(view.bounds.size))")
        chain(view)
    }
}

@MainActor func pause() async {
    try? await Task.sleep(for: .milliseconds(900))
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
    let path = Path()
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
                          styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    window.alphaValue = 0
    window.ignoresMouseEvents = true
    window.contentView = NSHostingView(rootView: Harness(path: path))
    window.orderFrontRegardless()
    await pause()
    report("first page only", window)
    path.numbers = [1]
    await pause()
    report("one page open", window)
    path.numbers = [1, 2]
    await pause()
    report("two pages open", window)
    path.numbers = []
    await pause()
    report("back to the first", window)
    exit(0)
}
app.run()
