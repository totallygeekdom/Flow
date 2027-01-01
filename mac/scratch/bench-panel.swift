// Scroll benchmark for Flow Mac's FULL SCREEN comments panel (380 wide, glass, dark). Runs in an invisible window placed off screen;
// it never takes focus and captures nothing.
//   swiftc -O -parse-as-library bench-panel.swift -o bench-panel && ./bench-panel
// Each variant copies the app's current row and page layout, then changes ONE thing.
import AppKit
import SwiftUI
import Translation
import NaturalLanguage
import ImageIO

struct V: OptionSet, Hashable {
    let rawValue: Int
    static let noTick = V(rawValue: 1)        // page body does not read the player's time
    static let noTranslate = V(rawValue: 2)   // no translationPresentation on each row
    static let noSelect = V(rawValue: 4)      // no textSelection
    static let plainText = V(rawValue: 8)     // no link/timestamp parsing
    static let cachedParse = V(rawValue: 16)  // parsed text cached, one shared detector
    static let noAvatar = V(rawValue: 32)
    static let noPointer = V(rawValue: 64)
    static let flat = V(rawValue: 128)        // LazyVStack not nested in the page's stacks
    static let paused = V(rawValue: 256)      // time never changes
    static let flips = V(rawValue: 512)       // window appearance reset and written back ~14 times a second
    static let noGlass = V(rawValue: 1024)    // flat fill behind the panel
    static let noOpenURL = V(rawValue: 2048)  // no per-row openURL environment override
    static let cachedAvatar = V(rawValue: 4096) // avatar decoded off the main thread and kept
    static let langDetect = V(rawValue: 8192)  // the app's per-comment language check
    static let inWindow = V(rawValue: 16384)   // split view + navigation stack, a card grid underneath
}

@MainActor var rowBodies = 0
@MainActor var parses = 0

@Observable @MainActor final class Ticker { var time = 0.0 }

struct Item: Identifiable { let id: Int; let author: String; let text: String; let avatar: URL }

@MainActor var cache: [String: AttributedString] = [:]
let sharedDetector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

@MainActor func attributed(_ text: String, _ v: V) -> AttributedString {
    if v.contains(.cachedParse), let hit = cache[text] { return hit }
    parses += 1
    var result = AttributedString(text)
    func link(_ range: Range<String.Index>, to url: URL) {
        guard let lower = AttributedString.Index(range.lowerBound, within: result),
              let upper = AttributedString.Index(range.upperBound, within: result) else { return }
        result[lower..<upper].link = url
    }
    let detector = v.contains(.cachedParse) ? sharedDetector
        : try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    if let detector {
        for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let range = Range(match.range, in: text), let url = match.url { link(range, to: url) }
        }
    }
    for match in text.matches(of: #/(?:(\d{1,2}):)?(\d{1,2}):(\d{2})/#) {
        if let url = URL(string: "flow-seek://1") { link(match.range, to: url) }
    }
    if v.contains(.cachedParse) { cache[text] = result }
    return result
}

struct Body_: View {
    let text: String
    let v: V
    @State private var popover = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                let t = v.contains(.plainText) ? Text(text) : Text(attributed(text, v))
                if v.contains(.noSelect) { t } else { t.textSelection(.enabled) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .modifier(Links(on: !v.contains(.noOpenURL)))
            if v.contains(.noTranslate) {
                Button("Translate") {}.buttonStyle(.link).font(.caption)
            } else {
                Button("Translate") { popover = true }
                    .translationPresentation(isPresented: $popover, text: text)
                    .buttonStyle(.link).font(.caption)
            }
        }
    }
}

struct Links: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.environment(\.openURL, OpenURLAction { _ in .handled }) } else { content }
    }
}

struct Pointer: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.pointerStyle(.link) } else { content }
    }
}

@MainActor let avatarCache = NSCache<NSURL, NSImage>()

struct CachedAvatar: View {
    let url: URL
    @State private var image: NSImage?
    var body: some View {
        ZStack {
            if let shown = image ?? avatarCache.object(forKey: url as NSURL) { Image(nsImage: shown).resizable().scaledToFill() }
            else { Circle().fill(.quaternary) }
        }
        .frame(width: 32, height: 32).clipShape(Circle())
        .task(id: url) {
            if avatarCache.object(forKey: url as NSURL) != nil { return }
            guard let (data, _) = try? await URLSession.shared.data(from: url) else { return }
            let cg = await Task.detached { () -> CGImage? in
                guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
                return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceThumbnailMaxPixelSize: 64] as CFDictionary)
            }.value
            guard let cg else { return }
            let made = NSImage(cgImage: cg, size: NSSize(width: 32, height: 32))
            avatarCache.setObject(made, forKey: url as NSURL)
            image = made
        }
    }
}

@MainActor var languages: [String: Bool] = [:]
@MainActor func isForeign(_ text: String) -> Bool {
    if let known = languages[text] { return known }
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(text)
    let foreign = recognizer.languageHypotheses(withMaximum: 1).first.map { $0.value >= 0.5 && $0.key != .english } ?? false
    languages[text] = foreign
    return foreign
}

struct Row: View {
    let item: Item
    let v: V
    var body: some View {
        rowBodies += 1
        return HStack(alignment: .top, spacing: 10) {
            if v.contains(.noAvatar) {
                Circle().fill(.quaternary).frame(width: 32, height: 32)
            } else if v.contains(.cachedAvatar) {
                CachedAvatar(url: item.avatar)
            } else {
                AsyncImage(url: item.avatar) { $0.resizable().scaledToFill() } placeholder: { Circle().fill(.quaternary) }
                    .frame(width: 32, height: 32).clipShape(Circle())
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Button { } label: { Text(item.author).fontWeight(.semibold) }
                        .buttonStyle(.plain).modifier(Pointer(on: !v.contains(.noPointer)))
                    Text("2 days ago").foregroundStyle(.secondary)
                }.font(.subheadline)
                Body_(text: item.text, v: v)
                if v.contains(.langDetect), isForeign(item.text) { Text("Translate").font(.caption) }
                HStack(spacing: 12) {
                    Label("1.2K", systemImage: "hand.thumbsup")
                    Button { } label: { Label("12 replies", systemImage: "chevron.down") }
                        .buttonStyle(.link).modifier(Pointer(on: !v.contains(.noPointer)))
                }.font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct Panel: ViewModifier {
    let glass: Bool
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        if glass {
            content.clipShape(shape).glassEffect(.regular, in: shape)
        } else {
            content.background(Color(white: 0.12), in: shape).clipShape(shape)
        }
    }
}

struct Surround: View {
    let items: [Item]
    let v: V
    let ticker: Ticker
    @State private var path = [1]
    var body: some View {
        if v.contains(.inWindow) {
            NavigationSplitView(columnVisibility: .constant(.detailOnly)) {
                List { ForEach(0..<6, id: \.self) { Text("Section \($0)") } }
            } detail: {
                NavigationStack(path: $path) {
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 20) {
                            ForEach(0..<60, id: \.self) { i in
                                VStack {
                                    Color.gray.aspectRatio(16 / 9, contentMode: .fit)
                                    Text("A video title \(i)").font(.headline).lineLimit(2)
                                    HStack { Button("More") {}; Button("Not interested") {} }.pointerStyle(.link)
                                }
                                .contextMenu { Button("Save") {} }.help("Why this is here")
                            }
                        }
                    }
                    .navigationDestination(for: Int.self) { _ in Page(items: items, v: v, ticker: ticker) }
                }
            }
        } else {
            Page(items: items, v: v, ticker: ticker)
        }
    }
}

struct Page: View {
    let items: [Item]
    let v: V
    let ticker: Ticker

    var body: some View {
        HStack(spacing: 0) {
            Color.black
            VStack(spacing: 0) {
                Text("1,234 Comments").font(.title3.bold()).padding(14)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(items) { Row(item: $0, v: v) }
                        }
                    }
                    .padding([.horizontal, .bottom], 14)
                }
            }
            .frame(width: 380)
            .modifier(Panel(glass: !v.contains(.noGlass)))
            .padding(12)
            .environment(\.colorScheme, .dark)
        }
        .background(LinearGradient(colors: [.purple, .blue], startPoint: .top, endPoint: .bottom))
    }
}

func scrolls(_ view: NSView) -> [NSScrollView] {
    (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrolls)
}

/// The comment list: the 380-wide one.
func findScroll(_ view: NSView) -> NSScrollView? {
    scrolls(view).first { abs($0.frame.width - 380) < 30 }
}

@MainActor func pump(_ seconds: Double = 0) {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    CATransaction.flush()
}

@MainActor func run(_ name: String, _ v: V, _ items: [Item]) {
    rowBodies = 0; parses = 0; cache = [:]; languages = [:]; avatarCache.removeAllObjects()
    let ticker = Ticker()
    let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: 1470, height: 956),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: .darkAqua)
    let host = NSHostingView(rootView: Surround(items: items, v: v, ticker: ticker))
    window.contentView = host
    window.orderFrontRegardless()
    let opened = CFAbsoluteTimeGetCurrent()
    host.layoutSubtreeIfNeeded(); window.displayIfNeeded(); pump()
    let openMs = (CFAbsoluteTimeGetCurrent() - opened) * 1000
    pump(1)
    let initialRows = rowBodies
    guard let scroll = findScroll(host) else { print("\(name): no scroll view"); return }
    var times: [Double] = []
    var y = 0.0
    // 40 points a frame, down then back up.
    for step in 0..<600 {
        y += step < 300 ? 40 : -40
        let start = CFAbsoluteTimeGetCurrent()
        if step % 15 == 0 && !v.contains(.paused) { ticker.time += 0.25 }
        if v.contains(.flips) && step % 4 == 0 {
            window.appearance = nil
            window.appearance = NSAppearance(named: .darkAqua)
        }
        scroll.contentView.scroll(to: NSPoint(x: 0, y: max(y, 0)))
        scroll.reflectScrolledClipView(scroll.contentView)
        _ = host.hitTest(NSPoint(x: 1470 - 200, y: 300 + Double(step % 7) * 40))
        host.layoutSubtreeIfNeeded(); window.displayIfNeeded(); pump()
        let took = (CFAbsoluteTimeGetCurrent() - start) * 1000
        times.append(took)
        Thread.sleep(forTimeInterval: max(0, (16.7 - took) / 1000))
    }
    let sorted = times.sorted()
    print(String(format: "%@ open %6.0fms  mean %6.2f  p95 %6.2f  p99 %6.2f  max %7.2f  >16.7ms %3d/600  rowsAtOpen %d  rowBodies %d  parses %d  end y %.0f",
                 name.padding(toLength: 14, withPad: " ", startingAt: 0), openMs,
                 times.reduce(0, +) / Double(times.count), sorted[570], sorted[594], sorted[599],
                 times.filter { $0 > 16.7 }.count, initialRows, rowBodies, parses,
                 scroll.contentView.bounds.origin.y))
    window.orderOut(nil); window.contentView = nil; window.close()
}

@main struct Main {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let dir = FileManager.default.temporaryDirectory.appending(path: "flow-bench")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let avatars: [URL] = (0..<20).map { i in
            let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 88, pixelsHigh: 88, bitsPerSample: 8,
                                       samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                       colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSColor(hue: Double(i) / 20, saturation: 0.6, brightness: 0.8, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: 88, height: 88).fill()
            NSGraphicsContext.restoreGraphicsState()
            let url = dir.appending(path: "\(i).png")
            try! rep.representation(using: .png, properties: [:])!.write(to: url)
            return url
        }
        let texts = [
            "Great video 😂😂 the part at 3:41 got me",
            "I've been waiting for this for months. The explanation of the second half is so much clearer than anything else I've found, and the examples really help.\nThanks for making it.",
            "source: https://example.com/a/long/path?x=1 — see 12:05 and 1:02:33",
            "first",
            "This is a much longer comment. " + String(repeating: "It keeps going with more thoughts about the topic and a few emoji 🎉. ", count: 6),
        ]
        let items = (0..<300).map {
            Item(id: $0, author: "@viewer\($0)", text: "\(texts[$0 % texts.count]) #\($0)", avatar: avatars[$0 % 20])
        }
        print("results:")
        // How long the very first language check takes (the Shorts panel opens with one).
        var t = CFAbsoluteTimeGetCurrent()
        _ = isForeign("Ceci est un commentaire en français")
        print(String(format: "first language check %.1f ms", (CFAbsoluteTimeGetCurrent() - t) * 1000))
        t = CFAbsoluteTimeGetCurrent()
        _ = isForeign("Dies ist ein anderer Kommentar auf Deutsch")
        print(String(format: "second language check %.1f ms", (CFAbsoluteTimeGetCurrent() - t) * 1000))
        print("warm-up:"); run("warmup", [], items)
        // Run three times, changing order, because single runs are noisy.
        let variants: [(String, V)] = [
            ("current", []), ("noAvatar", .noAvatar), ("cachedAvatar", .cachedAvatar),
            ("langDetect", .langDetect), ("inWindow", .inWindow), ("inWindow+cached", [.inWindow, .cachedAvatar]),
        ]
        for (name, v) in variants + variants.reversed() + variants { run(name, v.union(.noTick), items) }
    }
}
