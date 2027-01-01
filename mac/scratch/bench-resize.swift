// Window-resize benchmark for Flow Mac's video page, with a made-up page. Runs in a window far off
// screen; it never takes focus and captures nothing. Main-thread CPU time only, so GPU cost (glass,
// blur) does not show. Run with Low Power Mode on.
//   swiftc -O -parse-as-library bench-resize.swift -o bench-resize && ./bench-resize
import AppKit
import SwiftUI

enum Mode: String, CaseIterable {
    case live    // today's installed page: everything follows every step
    case hold    // the whole page keeps its size for the drag
    case steps   // video, title and columns follow; long text, comments and Up next step by 40
}

enum Part: String, CaseIterable { case description, comments, upNext, glassButtons }

@Observable @MainActor final class Drag { var held: CGSize? ; var active = false }

let words = "the quick brown fox jumps over the lazy dog and keeps on running past the edge of town "
let longText = String(repeating: words, count: 30)

struct Page: View {
    let drag: Drag
    let mode: Mode
    let without: Part?

    var body: some View {
        GeometryReader { geometry in
            page(size: mode == .hold ? drag.held ?? geometry.size : geometry.size)
        }
    }

    private func stepped(_ width: CGFloat) -> CGFloat? {
        mode == .steps && drag.active ? (width / 40).rounded(.down) * 40 : nil
    }

    private func page(size: CGSize) -> some View {
        let side = min(max(size.width * 0.3, 320), 420)
        let main = size.width - 40 - side - 20
        let height = max(min(main * 9 / 16, size.height - 150), 180)
        return ScrollView {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 12) {
                    Rectangle().fill(.black).frame(height: height)
                    Text("A made-up video with a fairly long title to wrap").font(.title2.bold()).lineLimit(1)
                    HStack(spacing: 8) {
                        ForEach(["Like", "Save", "Download", "Mark watched", "Share", "Background"], id: \.self) { title in
                            let label = Label(title, systemImage: "bookmark").padding(.horizontal, 12).frame(height: 28)
                            if without == .glassButtons { label.background(.quaternary, in: .capsule) }
                            else { label.glassEffect(.regular.interactive(), in: .capsule) }
                        }
                    }
                    if without != .description {
                        Text(longText).lineLimit(3).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(.quaternary, in: .rect(cornerRadius: 12))
                            .frame(width: stepped(main))
                    }
                    if without != .comments {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            ForEach(0..<40, id: \.self) { index in
                                HStack(alignment: .top, spacing: 10) {
                                    Circle().fill(.quaternary).frame(width: 32, height: 32)
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("@someone \(index) · 2 days ago").font(.subheadline)
                                        Text(String(repeating: words, count: 1 + index % 4)).textSelection(.enabled)
                                        Label("12", systemImage: "hand.thumbsup")
                                    }
                                }
                            }
                        }
                        .frame(width: stepped(main), alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(spacing: 8) {
                    if without != .upNext {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(0..<60, id: \.self) { index in
                                HStack(alignment: .top, spacing: 12) {
                                    Rectangle().fill(.quaternary).frame(width: 168, height: 94)
                                        .clipShape(.rect(cornerRadius: 10))
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Another made-up video \(index) with a long title").font(.headline).lineLimit(2)
                                        Text("A Channel").foregroundStyle(.secondary)
                                        Text("1.2M views · 2 days ago").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                        .frame(width: stepped(side))
                    }
                }
                .frame(width: side)
            }
            .padding(20)
            .frame(width: mode == .hold ? drag.held?.width : nil)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }
}

func cpuMilliseconds() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1_000_000 }

@MainActor func measure(_ mode: Mode, without: Part?) async {
    let drag = Drag()
    let window = NSWindow(contentRect: NSRect(x: -6000, y: 0, width: 1500, height: 900),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let host = NSHostingView(rootView: Page(drag: drag, mode: mode, without: without))
    host.sizingOptions = []
    window.contentView = host
    window.orderFrontRegardless()
    try? await Task.sleep(for: .seconds(1))
    var steps: [Double] = []
    for _ in 0..<3 {
        drag.active = true
        drag.held = CGSize(width: window.frame.width, height: window.frame.height)
        for width in Array(stride(from: 1500, through: 1000, by: -5)) + Array(stride(from: 1000, through: 1500, by: 5)) {
            let start = cpuMilliseconds()
            window.setFrame(NSRect(x: -6000, y: 0, width: CGFloat(width), height: 900), display: true)
            window.layoutIfNeeded()
            window.displayIfNeeded()
            CATransaction.flush()
            try? await Task.sleep(for: .milliseconds(8))
            steps.append(cpuMilliseconds() - start)
        }
        drag.active = false
        drag.held = nil
        try? await Task.sleep(for: .milliseconds(200))
    }
    window.close()
    let sorted = steps.sorted()
    let mean = steps.reduce(0, +) / Double(steps.count)
    print(String(format: "%-6@ without %-13@ mean %6.2f ms  p95 %6.2f ms  worst %6.2f ms",
                 mode.rawValue as NSString, (without?.rawValue ?? "-") as NSString,
                 mean, sorted[Int(Double(sorted.count) * 0.95)], sorted.last!))
}

@main struct Bench {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            print("Low Power Mode: \(ProcessInfo.processInfo.isLowPowerModeEnabled)")
            for mode in Mode.allCases { await measure(mode, without: nil) }
            for part in Part.allCases { await measure(.live, without: part) }
            exit(0)
        }
        app.run()
    }
}
