import SwiftUI

/// Android's persona card: the badge, who the engine takes you for, and how much it has to go on.
struct PersonaCard: View {
    let persona: TastePersona
    let maturity: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                PersonaEmblem(icon: persona.icon, size: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(persona.title).font(.title2.weight(.semibold))
                    Text(persona.summary).foregroundStyle(.secondary)
                }
            }
            VStack(spacing: 4) {
                HStack {
                    Text("Profile maturity")
                    Spacer()
                    Text(maturity.tastePercent).foregroundStyle(.secondary)
                }
                ProgressView(value: maturity.clampedShare)
            }
            .accessibilityElement(children: .combine)
        }
        .padding(.vertical, 6)
    }
}

struct PersonaEmblem: View {
    let icon: String
    let size: CGFloat

    var body: some View {
        Text(icon)
            .font(.system(size: size * 0.45))
            .frame(width: size, height: size)
            .background(Color.accentColor.opacity(0.22), in: Circle())
    }
}

/// Android's "Taste shape": your whole profile as a filled shape, and this time of day as an outline.
struct TasteShapeChart: View {
    static let axes = ["Pacing", "Complexity", "Duration preference", "Live affinity", "Topic breadth"]
    static let caption = "Your profile against what you watch at this time of day"

    let profile: [Double]
    let now: [Double]

    var body: some View {
        VStack(spacing: 12) {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2 * 0.92
                let full = Array(repeating: 1.0, count: Self.axes.count)
                let grid = GraphicsContext.Shading.color(.secondary.opacity(0.3))
                for ring in 1...4 {
                    context.stroke(polygon(center, radius * Double(ring) / 4, full), with: grid, lineWidth: 1)
                }
                for index in full.indices {
                    var spoke = Path()
                    spoke.move(to: center)
                    spoke.addLine(to: point(center, radius, index, full.count))
                    context.stroke(spoke, with: grid, lineWidth: 1)
                }
                let shape = polygon(center, radius, profile)
                context.fill(shape, with: .color(.accentColor.opacity(0.28)))
                context.stroke(shape, with: .color(.accentColor), lineWidth: 2)
                context.stroke(polygon(center, radius, now), with: .color(.primary.opacity(0.55)), lineWidth: 2)
            }
            .aspectRatio(1, contentMode: .fit)
            .frame(maxWidth: 280)
            // Android's chart has no axis names; the bars below carry them. A tooltip says what each corner is.
            .hoverHelp("Clockwise from the top: \(Self.axes.joined(separator: ", "))")
            .accessibilityLabel(Self.caption)
            HStack(spacing: 16) {
                legend("Profile", .accentColor)
                legend("Now", .primary.opacity(0.55))
            }
            Text(Self.caption).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private func legend(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 9, height: 9)
            Text(title).font(.caption)
        }
    }

    /// Corner `index` of `count`, the first one straight up.
    private func point(_ center: CGPoint, _ radius: Double, _ index: Int, _ count: Int) -> CGPoint {
        let angle = -Double.pi / 2 + 2 * Double.pi * Double(index) / Double(count)
        return CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
    }

    private func polygon(_ center: CGPoint, _ radius: Double, _ values: [Double]) -> Path {
        var path = Path()
        for (index, value) in values.enumerated() {
            let corner = point(center, radius * value.clampedShare, index, values.count)
            if index == 0 { path.move(to: corner) } else { path.addLine(to: corner) }
        }
        path.closeSubpath()
        return path
    }
}

/// A title over a bar, with a line underneath and room for a number or a menu at the side.
struct TasteMeterRow<Trailing: View>: View {
    let title: String
    let value: Double?
    let detail: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).lineLimit(1)
                if let value { ProgressView(value: value.clampedShare) }
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            trailing
        }
    }
}

/// The ⋯ button on an interest or a channel.
struct TasteMenu<Items: View>: View {
    let name: String
    @ViewBuilder var items: Items

    var body: some View {
        Menu {
            items
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .tooltip("More options for \(name)")
    }
}

extension Double {
    var clampedShare: Double { min(max(self, 0), 1) }
    var tastePercent: String { "\(Int((clampedShare * 100).rounded()))%" }
}

/// The top of Android's settings list: Your taste, showing the persona the engine has settled on.
struct PersonaEntryRow: View {
    @Environment(LibraryModel.self) private var library
    @State private var persona: TastePersona?

    var body: some View {
        HStack(spacing: 10) {
            if let persona {
                PersonaEmblem(icon: persona.icon, size: 34)
            } else {
                ProgressView().controlSize(.small).frame(width: 34, height: 34)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Your taste").font(.caption).foregroundStyle(.secondary)
                Text(persona?.title ?? "Reading your profile").lineLimit(1)
            }
        }
        .padding(.vertical, 4)
        .hoverHelp(persona?.summary ?? "See how Flow sees you")
        .task(id: library.totalInteractions) {
            persona = try? await SharedRecommendations.tasteDetails(blockedChannelIds: []).persona
        }
    }
}
