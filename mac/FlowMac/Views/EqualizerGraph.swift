import AppKit
import SwiftUI

/// Android's response curve on a log axis from 20 Hz to 20 kHz, drawn from the same numbers the
/// sound runs through. When `editable`, a point drags for frequency and gain, a click on a point
/// picks it and a click on empty space adds a band there.
struct EqualizerGraph: View {
    let bands: [EqualizerSnapshot.Band]
    var bassBoost = 0.0
    var selected: Int?
    var showsPoints = true
    var showsLabels = true
    var editable = false
    var onSelect: (Int) -> Void = { _ in }
    var onAdd: (_ frequency: Double, _ gain: Double) -> Void = { _, _ in }
    /// A point being dragged, to be heard; nil when the drag is over.
    var onPreview: ((Int, EqualizerSnapshot.Band)?) -> Void = { _ in }
    var onCommit: (Int, EqualizerSnapshot.Band) -> Void = { _, _ in }

    private struct Drag {
        let hit: Int?
        var band: EqualizerSnapshot.Band?
        var moved = false
    }

    @State private var drag: Drag?

    private static let points = 128
    private static let inset: CGFloat = 14
    private static let radius: CGFloat = 9

    private var range: Double { bassBoost > 12 || bands.contains { abs($0.gain) > 12 } ? 24 : 12 }

    private var live: [EqualizerSnapshot.Band] {
        var live = bands
        if let drag, let hit = drag.hit, let band = drag.band, live.indices.contains(hit) { live[hit] = band }
        return live
    }

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in draw(&context, size) }
                .contentShape(Rectangle())
                .gesture(gesture(geometry.size), including: editable ? .all : .none)
        }
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityLabel("Response curve, \(bands.count) bands.\(editable ? " Drag a point to change it." : "")")
    }

    private func x(_ frequency: Double, _ size: CGSize) -> CGFloat {
        Self.inset + CGFloat(CoreEqualizer.fraction(of: frequency)) * (size.width - 2 * Self.inset)
    }

    private func y(_ db: Double, _ size: CGSize) -> CGFloat {
        size.height / 2 - CGFloat(min(max(db, -range), range) / range) * (size.height / 2 - Self.inset)
    }

    private func frequency(at position: CGFloat, _ size: CGSize) -> Double {
        CoreEqualizer.frequency(at: Double((position - Self.inset) / max(size.width - 2 * Self.inset, 1))).rounded()
    }

    private func gain(at position: CGFloat, _ size: CGSize) -> Double {
        let db = Double((size.height / 2 - position) / max(size.height / 2 - Self.inset, 1)) * range
        return (min(max(db, -range), range) * 10).rounded() / 10
    }

    private func curve(_ levels: [Double], upTo fraction: Double = 1, _ size: CGSize) -> Path {
        Path { path in
            for (index, level) in levels.enumerated() {
                let at = Double(index) / Double(levels.count - 1)
                guard at <= fraction else { break }
                let point = CGPoint(x: Self.inset + CGFloat(at) * (size.width - 2 * Self.inset), y: y(level, size))
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        let grid = GraphicsContext.Shading.color(.secondary.opacity(0.18))
        for (frequency, name) in [(100.0, "100"), (1_000, "1k"), (10_000, "10k")] {
            let at = x(frequency, size)
            context.stroke(Path { $0.move(to: CGPoint(x: at, y: 0)); $0.addLine(to: CGPoint(x: at, y: size.height)) },
                           with: grid, lineWidth: 1)
            if showsLabels {
                context.draw(Text(name).font(.caption2).foregroundStyle(.secondary),
                             at: CGPoint(x: at + 4, y: size.height - 4), anchor: .bottomLeading)
            }
        }
        let zero = y(0, size)
        context.stroke(Path { $0.move(to: CGPoint(x: 0, y: zero)); $0.addLine(to: CGPoint(x: size.width, y: zero)) },
                       with: .color(.secondary.opacity(0.45)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        if showsLabels {
            context.draw(Text("0").font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: 6, y: zero - 2),
                         anchor: .bottomLeading)
            context.draw(Text("+\(Int(range))").font(.caption2).foregroundStyle(.secondary), at: CGPoint(x: 6, y: 4),
                         anchor: .topLeading)
        }

        let shown = live
        let line = curve(CoreEqualizer.response(shown, points: Self.points), size)
        var area = line
        area.addLine(to: CGPoint(x: size.width - Self.inset, y: zero))
        area.addLine(to: CGPoint(x: Self.inset, y: zero))
        area.closeSubpath()
        context.fill(area, with: .color(.accentColor.opacity(0.14)))
        if bassBoost > 0 {
            context.stroke(curve(CoreEqualizer.bassResponse(bassBoost, points: Self.points), upTo: 0.5, size),
                           with: .color(.secondary), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
        }
        context.stroke(line, with: .color(.accentColor),
                       style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

        guard showsPoints else { return }
        for (index, band) in shown.enumerated() {
            let center = CGPoint(x: x(band.frequency, size),
                                 y: y(CoreEqualizer.level(shown, at: band.frequency), size))
            let picked = index == selected || drag?.hit == index
            let circle = Path(ellipseIn: CGRect(x: center.x - Self.radius, y: center.y - Self.radius,
                                                width: 2 * Self.radius, height: 2 * Self.radius))
            context.fill(circle, with: picked ? .color(.accentColor) : .color(Color(nsColor: .controlBackgroundColor)))
            context.stroke(circle, with: .color(band.isOn ? .accentColor : .secondary),
                           style: StrokeStyle(lineWidth: 1.5, dash: band.isOn ? [] : [2, 2]))
            context.draw(Text("\(index + 1)").font(.caption2.bold())
                .foregroundStyle(picked ? Color.white : band.isOn ? Color.accentColor : Color.secondary), at: center)
        }
    }

    private func nearest(to position: CGPoint, _ size: CGSize) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for (index, band) in bands.enumerated() {
            let distance = hypot(position.x - x(band.frequency, size),
                                 position.y - y(CoreEqualizer.level(bands, at: band.frequency), size))
            if distance <= (best?.distance ?? 18) { best = (index, distance) }
        }
        return best?.index
    }

    private func gesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                var now = drag ?? Drag(hit: nearest(to: value.startLocation, size))
                if hypot(value.translation.width, value.translation.height) > 3 { now.moved = true }
                if now.moved, let hit = now.hit, bands.indices.contains(hit) {
                    var band = bands[hit]
                    let before = now.band ?? band
                    band.frequency = frequency(at: value.location.x, size)
                    if band.hasGain {
                        band.gain = gain(at: value.location.y, size)
                        if (band.gain > 0) != (before.gain > 0) {
                            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                        }
                    }
                    now.band = band
                    onPreview((hit, band))
                }
                drag = now
            }
            .onEnded { value in
                if let hit = drag?.hit {
                    if let band = drag?.band { onCommit(hit, band) } else { onSelect(hit) }
                } else if drag?.moved != true, bands.count < 20 {
                    onAdd(frequency(at: value.location.x, size), gain(at: value.location.y, size))
                }
                drag = nil
                onPreview(nil)
            }
    }
}
