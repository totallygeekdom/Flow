// Scroll benchmark for Flow Mac's Home grid. Runs in a window placed far off screen; it never
// takes focus and captures nothing. Main-thread time only: GPU cost (glass) may not show.
//   swiftc -O -parse-as-library bench-home.swift -o bench-home && ./bench-home
// Each variant copies the app's current card and page, then changes ONE thing.
import AppKit
import SwiftUI
import ImageIO

struct V: OptionSet {
    let rawValue: Int
    static let flatButtons = V(rawValue: 1)    // bordered instead of glass
    static let noButtons = V(rawValue: 2)
    static let smallThumbs = V(rawValue: 4)    // 480x270 files instead of 1280x720
    static let decodedThumbs = V(rawValue: 8)  // downsampled off the main thread, cached
    static let noImages = V(rawValue: 16)
    static let autoplayOn = V(rawValue: 32)    // card frames kept in page @State (Home with autoplay)
    static let noMenu = V(rawValue: 64)
    static let noHistory = V(rawValue: 128)    // no linear history search per card
    static let noVisibility = V(rawValue: 256)
    static let republish = V(rawValue: 512)    // Home state replaced 4 times a second
    static let relativeDate = V(rawValue: 1024) // a new date formatter per card draw (04cefde)
    static let lightButtons = V(rawValue: 2048)   // the proposed flat capsule style
    static let oneVisibility = V(rawValue: 4096)  // one watcher on the scroll view, not one per card
}

@MainActor var cardBodies = 0
@MainActor var pageBodies = 0
@MainActor var seenIds: Set<String> = []

struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline).padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color.primary.opacity(configuration.isPressed ? 0.18 : 0.08), in: Capsule())
            .contentShape(Capsule())
    }
}

struct Item: Identifiable, Equatable { let id: String; let title: String; let big: URL; let small: URL; let avatar: URL }

@Observable @MainActor final class Feed { var cards: [Item] = []; var version = 0 }

let history: [(id: String, progress: Double)] = (0..<3000).map { ("h\($0)", 0.5) }

struct Frames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

@MainActor let thumbCache = NSCache<NSURL, NSImage>()

struct Decoded: View {
    let url: URL
    @State private var image: NSImage?
    var body: some View {
        ZStack {
            if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fill) }
            else { Rectangle().fill(.quaternary) }
        }
        .task(id: url) {
            if let hit = thumbCache.object(forKey: url as NSURL) { image = hit; return }
            let cg = await Task.detached { () -> CGImage? in
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceThumbnailMaxPixelSize: 640] as CFDictionary)
            }.value
            guard let cg else { return }
            let made = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            thumbCache.setObject(made, forKey: url as NSURL)
            image = made
        }
    }
}

struct Buttons: View {
    let v: V
    var body: some View {
        let row = HStack(spacing: 4) {
            Button {} label: { Label("I want more like this", systemImage: "hand.thumbsup").frame(maxWidth: .infinity) }
            Button {} label: { Label("Not interested", systemImage: "hand.thumbsdown").frame(maxWidth: .infinity) }
            Button {} label: { Image(systemName: "eye") }.help("Mark watched")
        }
        .buttonBorderShape(.capsule).controlSize(.small).lineLimit(1).pointerStyle(.link)
        if v.contains(.lightButtons) { row.buttonStyle(CardButtonStyle()) }
        else if v.contains(.flatButtons) { row.buttonStyle(.bordered) } else { row.buttonStyle(.glass) }
    }
}

struct Menu_: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on {
            content.contextMenu {
                Menu("Save to Playlist") { ForEach(0..<8, id: \.self) { Button("List \($0)") {} } }
                Toggle("Watch Later", isOn: .constant(false))
                Button("Download") {}
                Section("Channel") { Button("Go to Channel") {}; Button("Subscribe") {} }
                Section("Recommendations") { Button("More") {}; Button("Not Interested") {}; Button("Watched") {} }
            }
        } else { content }
    }
}

struct Visibility: ViewModifier {
    let on: Bool
    @State private var visible = false
    func body(content: Content) -> some View {
        if on {
            content.onScrollVisibilityChange(threshold: 0.5) { visible = $0 }
                .task(id: visible) { if visible { try? await Task.sleep(for: .seconds(1)) } }
        } else { content }
    }
}

struct Card: View {
    let item: Item
    let v: V
    var body: some View {
        cardBodies += 1
        if v.contains(.relativeDate) {
            let formatter = RelativeDateTimeFormatter()
            formatter.unitsStyle = .full
            _ = formatter.localizedString(from: DateComponents(day: -2))
        }
        let watched = v.contains(.noHistory) ? 0.5 : (history.first { $0.id == "h2500" }?.progress ?? 0)
        if !v.contains(.noHistory) { _ = history.first { $0.id == item.id } }   // the eye's isWatched
        let url = v.contains(.smallThumbs) ? item.small : item.big
        return VStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 8) {
                Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        if v.contains(.noImages) { Rectangle().fill(.quaternary) }
                        else if v.contains(.decodedThumbs) { Decoded(url: url) }
                        else { AsyncImage(url: url) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: { Rectangle().fill(.quaternary) } }
                    }
                    .overlay(alignment: .bottom) {
                        GeometryReader { g in Rectangle().fill(.red).frame(width: g.size.width * watched) }.frame(height: 4)
                    }
                    .clipShape(.rect(cornerRadius: 16, style: .continuous))
                    .overlay(alignment: .bottomTrailing) {
                        Text("12:34").font(.caption2.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(.black.opacity(0.7), in: Capsule()).foregroundStyle(.white).padding(7)
                    }
                HStack(alignment: .top, spacing: 10) {
                    AsyncImage(url: item.avatar) { $0.resizable() } placeholder: { Circle().fill(.quaternary) }
                        .frame(width: 36, height: 36).clipShape(Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.headline).lineLimit(2)
                        Text("A Channel · 1.2M views · 2 days ago").font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .contentShape(Rectangle()).pointerStyle(.link)
            if !v.contains(.noButtons) { Buttons(v: v) }
        }
        .modifier(Menu_(on: !v.contains(.noMenu)))
        .help("Why this is here")
        .background {
            if v.contains(.autoplayOn) {
                GeometryReader { g in Color.clear.preference(key: Frames.self, value: [item.id: g.frame(in: .named("home"))]) }
            }
        }
        .modifier(Visibility(on: !v.contains(.noVisibility) && !v.contains(.oneVisibility)))
    }
}

struct Watch: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on {
            content.onScrollTargetVisibilityChange(idType: String.self, threshold: 0.5) { seenIds.formUnion($0) }
        } else { content }
    }
}

struct Page: View {
    let feed: Feed
    let v: V
    @State private var frames: [String: CGRect] = [:]
    var body: some View {
        pageBodies += 1
        let columns = Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: 3)
        let _ = (frames.count, feed.version)
        return ScrollView {
            VStack(spacing: 20) {
                LazyVGrid(columns: columns, spacing: 20) { ForEach(feed.cards.prefix(3)) { Card(item: $0, v: v) } }.scrollTargetLayout()
                LazyVGrid(columns: columns, spacing: 20) { ForEach(feed.cards.dropFirst(3)) { Card(item: $0, v: v) } }.scrollTargetLayout()
            }
            .padding(16)
        }
        .coordinateSpace(name: "home")
        .modifier(Watch(on: v.contains(.oneVisibility)))
        .onPreferenceChange(Frames.self) { frames = $0 }
    }
}

func findScroll(_ view: NSView) -> NSScrollView? {
    if let s = view as? NSScrollView { return s }
    for sub in view.subviews { if let s = findScroll(sub) { return s } }
    return nil
}

@MainActor func pump(_ seconds: Double = 0) {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    CATransaction.flush()
}

@MainActor func run(_ name: String, _ v: V, _ items: [Item]) {
    cardBodies = 0; pageBodies = 0; seenIds = []; thumbCache.removeAllObjects(); URLCache.shared.removeAllCachedResponses()
    let feed = Feed(); feed.cards = items
    let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 1150, height: 850),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let host = NSHostingView(rootView: Page(feed: feed, v: v))
    window.contentView = host
    window.orderFrontRegardless()
    host.layoutSubtreeIfNeeded(); window.displayIfNeeded(); pump(1.5)
    guard let scroll = findScroll(host) else { print("\(name): no scroll view"); return }
    var times: [Double] = []
    var y = 0.0
    for step in 0..<600 {
        y += step < 300 ? 50 : -50
        let start = CFAbsoluteTimeGetCurrent()
        if v.contains(.republish) && step % 15 == 0 { feed.cards = items.map { $0 }; feed.version += 1 }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(y, 0)))
        scroll.reflectScrolledClipView(scroll.contentView)
        host.layoutSubtreeIfNeeded(); window.displayIfNeeded(); pump()
        let took = (CFAbsoluteTimeGetCurrent() - start) * 1000
        times.append(took)
        Thread.sleep(forTimeInterval: max(0, (16.7 - took) / 1000))
    }
    let sorted = times.sorted()
    print(String(format: "%@ mean %6.2f  p95 %6.2f  p99 %6.2f  max %7.2f  >16.7ms %3d/600  cardBodies %d  pageBodies %d",
                 name.padding(toLength: 16, withPad: " ", startingAt: 0),
                 times.reduce(0, +) / Double(times.count), sorted[570], sorted[594], sorted[599],
                 times.filter { $0 > 16.7 }.count, cardBodies, pageBodies))
    if v.contains(.oneVisibility) { print("    cards reported on screen by the one watcher: \(seenIds.count) of the \(cardBodies) drawn") }
    window.orderOut(nil); window.contentView = nil; window.close()
}

@MainActor func picture(_ width: Int, _ height: Int, _ seed: Int, _ url: URL) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    var random = SystemRandomNumberGenerator()
    for _ in 0..<400 {
        NSColor(hue: .random(in: 0...1, using: &random), saturation: 0.6, brightness: 0.8, alpha: 0.6).setFill()
        NSRect(x: .random(in: 0...Double(width)), y: .random(in: 0...Double(height)),
               width: Double(width) / 8, height: Double(height) / 8).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])!.write(to: url)
}

@main struct Main {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let dir = FileManager.default.temporaryDirectory.appending(path: "flow-bench-home")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let items: [Item] = (0..<200).map { i in
            let big = dir.appending(path: "b\(i).jpg"), small = dir.appending(path: "s\(i).jpg")
            let avatar = dir.appending(path: "a\(i % 20).jpg")
            picture(1280, 720, i, big); picture(480, 270, i, small)
            if i < 20 { picture(88, 88, i, avatar) }
            return Item(id: "v\(i)", title: "A fairly long video title about something interesting, part \(i)",
                        big: big, small: small, avatar: avatar)
        }
        print("warm-up:"); run("warmup", [], items)
        print("results:")
        for (name, v): (String, V) in [
            ("current", []), ("flatButtons", .flatButtons), ("noButtons", .noButtons),
            ("smallThumbs", .smallThumbs), ("decodedThumbs", .decodedThumbs), ("noImages", .noImages),
            ("autoplayOn", .autoplayOn), ("noMenu", .noMenu), ("noHistory", .noHistory),
            ("noVisibility", .noVisibility), ("republish", .republish), ("relativeDate", .relativeDate),
            ("lightButtons", .lightButtons), ("oneVisibility", .oneVisibility),
            ("fixed", [.lightButtons, .oneVisibility]), ("current-again", []),
        ] { run(name, v, items) }
    }
}
