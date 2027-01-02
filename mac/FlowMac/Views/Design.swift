import SwiftUI

/// The shapes and controls every screen shares, so the app follows macOS's look in one place.
/// Use these instead of writing a corner size or a chip by hand.
enum Design {
    /// A video or playlist picture on a card.
    static let thumbnailRadius: CGFloat = 16
    /// The smaller picture at the start of a list row.
    static let rowThumbnailRadius: CGFloat = 10
    /// A tinted box that groups related things.
    static let panelRadius: CGFloat = 20
}

extension View {
    /// Rounds a picture's corners. "Continuous" is the smooth curve macOS uses for its own shapes.
    func thumbnailShape(_ radius: CGFloat = Design.thumbnailRadius) -> some View {
        clipShape(.rect(cornerRadius: radius, style: .continuous))
    }

    /// The soft box behind a group of things.
    func panelSurface() -> some View {
        background(.quaternary.opacity(0.5), in: .rect(cornerRadius: Design.panelRadius, style: .continuous))
    }

    /// A search box within a page, as a glass capsule.
    func searchCapsule() -> some View {
        textFieldStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .glassEffect()
    }

    /// The padding and height of a label in a row of glass capsules (see `glassPill`).
    func pillLabel() -> some View {
        padding(.horizontal, 12).frame(height: 28).contentShape(Capsule())
    }

    /// One glass capsule for buttons, menus and share links that sit together. The system's glass
    /// button style left menus and share links flat grey on the Mac, so each draws its own.
    /// The control's label takes `pillLabel`.
    func glassPill() -> some View {
        menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .glassEffect(.regular.interactive(), in: .capsule)
            .fixedSize()
    }

    /// The label of a round icon button, so a row of them comes out the same size.
    func roundIconLabel() -> some View {
        frame(width: 36, height: 36).contentShape(Circle())
    }

    /// A round glass button, menu or share link, drawn the way `glassPill` is. Its label takes
    /// `roundIconLabel`.
    func roundGlass() -> some View {
        menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .glassEffect(.regular.interactive(), in: .circle)
            .fixedSize()
    }

    /// A page's chips or tabs under the title bar. The page scrolls under both as one soft blur;
    /// without `.soft`, macOS draws a line and a hard edge.
    func topBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        safeAreaBar(edge: .top, content: bar)
            .scrollEdgeEffectStyle(.soft, for: .top)
    }

    /// For a page with two columns. macOS blurs behind the title bar one scroll view at a time,
    /// which cut the blur off with a hard edge where a column started, so this draws a single blur
    /// across the whole page instead.
    func oneTitleBarBlur() -> some View {
        modifier(OneTitleBarBlur())
    }

    /// The pill over a thumbnail: a length, "LIVE", or a count of videos.
    func thumbnailBadge() -> some View {
        font(.caption2.monospacedDigit().weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.black.opacity(0.7), in: Capsule())
            .foregroundStyle(.white)
            .padding(7)
    }
}

extension View {
    /// For a sideways row inside a page with a margin. The row reaches the window's edges, so
    /// macOS lets its pictures slide on under the glass sidebar, and at rest its first picture
    /// still lines up with the page. Apply it to the horizontal ScrollView itself.
    func pageRow(_ edges: Edge.Set = .horizontal, margin: CGFloat = 16) -> some View {
        contentMargins(edges, margin, for: .scrollContent)
            .padding(edges, -margin)
    }
}

extension View {
    /// The button under an empty or failed page.
    /// A text button on a page itself, shaped like the glass controls beside it. Sheets and
    /// alerts keep the system's own buttons.
    func capsuleButton() -> some View {
        buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .clickable()
    }

    func emptyStateButton() -> some View {
        buttonStyle(.glass)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .clickable()
    }
}

/// The heading of a row that has a page of its own. The arrow sits beside the title, as on
/// Android, "See All" ends the line, and the whole line lights up under the pointer. Use it as the
/// label of the link or button that opens the page.
struct ShelfHeading<Title: View>: View {
    @ViewBuilder let title: Title
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 6) {
            title
            Image(systemName: "chevron.right")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text("See All")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.tint)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(.quaternary, in: Capsule())
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.quaternary.opacity(isHovering ? 0.6 : 0), in: .rect(cornerRadius: 9, style: .continuous))
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        // The title stays in line with the row under it.
        .padding(.horizontal, -8)
    }
}

/// A choice shown as a glass capsule that opens a menu, in place of a grey pop-up button. The
/// capsule reads `current`; `title` is its tooltip.
struct FilterMenu<Value: Hashable, Options: View>: View {
    let title: String
    let current: String
    @Binding var selection: Value
    @ViewBuilder let options: Options

    var body: some View {
        Menu {
            Picker(title, selection: $selection) { options }
                .pickerStyle(.inline)
                .labelsHidden()
        } label: {
            HStack(spacing: 5) {
                Text(current)
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            .pillLabel()
        }
        .glassPill()
        .tooltip(title)
        .clickable()
    }
}

/// A capsule of Liquid Glass that picks a filter; the chosen one is filled with the accent colour.
struct FlowChip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    init(_ title: String, isSelected: Bool, action: @escaping () -> Void) {
        self.title = title
        self.isSelected = isSelected
        self.action = action
    }

    var body: some View {
        Group {
            if isSelected {
                Button(title, action: action).buttonStyle(.glassProminent)
            } else {
                Button(title, action: action).buttonStyle(.glass)
            }
        }
        .buttonBorderShape(.capsule)
        .clickable()
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct OneTitleBarBlur: ViewModifier {
    @Environment(\.isPageHidden) private var isPageHidden

    func body(content: Content) -> some View {
        GeometryReader { space in
            content
                .scrollEdgeEffectHidden(true, for: .top)
                .overlay {
                    // The safe area's top is the title bar, plus the page's own bar if it has one.
                    TopBlur()
                        .frame(height: space.safeAreaInsets.top + TopBlur.fade)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .ignoresSafeArea(.container, edges: .top)
                }
        }
        .toolbarBackgroundVisibility(isPageHidden ? .automatic : .hidden, for: .windowToolbar)
    }
}

/// One blur behind the title bar and a row stuck under it, fading out just below the row. For rows
/// that start inside the page, which `topBar` can't do. Give it `.padding(.bottom, -TopBlur.fade)`.
struct TopBlur: View {
    static let fade: CGFloat = 16

    var body: some View {
        Rectangle()
            .fill(.regularMaterial)
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: Self.fade)
                }
            }
            .allowsHitTesting(false)
    }
}

extension View {
    /// What a control's symbol does when used: morphs into its new state (play into pause), and
    /// the skip, step and previous or next symbols move their own way. Still with Reduce Motion.
    func symbolSwap(_ symbol: String) -> some View { modifier(SymbolSwap(symbol: symbol)) }
}

private struct SymbolSwap: ViewModifier {
    let symbol: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Optional: not every place with an icon button has the player.
    @Environment(PlayerController.self) private var controller: PlayerController?

    /// How often this symbol's action has run, by button, key or media key.
    private func count(_ nudge: PlayerNudge) -> Int { controller?.nudges[nudge] ?? 0 }

    func body(content: Content) -> some View {
        moved(content)
            .contentTransition(.symbolEffect(.replace))
            .symbolEffectsRemoved(reduceMotion)
            .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: symbol)
            // The button's own move, if the same click causes one, stays with its neighbours'.
            .geometryGroup()
    }

    @ViewBuilder
    private func moved(_ content: Content) -> some View {
        if symbol.hasPrefix("gobackward") {
            content.symbolEffect(.rotate.counterClockwise.byLayer, value: count(.back))
        } else if symbol.hasPrefix("goforward") {
            content.symbolEffect(.rotate.clockwise.byLayer, value: count(.forward))
        } else if symbol == "backward.frame.fill" {
            content.symbolEffect(.wiggle.backward, value: count(.stepBack))
        } else if symbol == "forward.frame.fill" {
            content.symbolEffect(.wiggle.forward, value: count(.stepForward))
        } else if symbol == "backward.end.fill" || symbol == "backward.fill" {
            content.modifier(SkipSlide(nudge: .previous, direction: -1))
        } else if symbol == "forward.end.fill" || symbol == "forward.fill" {
            content.modifier(SkipSlide(nudge: .next, direction: 1))
        } else {
            content
        }
    }
}

/// Previous and Next, as in Apple Music: the arrow leaves the way it points while the next one
/// comes in behind it. Once for each use; still with Reduce Motion.
private struct SkipSlide: ViewModifier {
    let nudge: PlayerNudge
    let direction: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PlayerController.self) private var controller: PlayerController?
    @State private var slides = 0

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            KeyframeAnimator(initialValue: CGFloat(0), trigger: slides) { progress in
                let direction = direction
                ZStack {
                    content
                        .visualEffect { view, space in view.offset(x: direction * space.size.width * progress) }
                        .opacity(1 - progress)
                    content
                        .visualEffect { view, space in view.offset(x: direction * space.size.width * (progress - 1)) }
                        .opacity(progress)
                }
            } keyframes: { _ in
                CubicKeyframe(1, duration: 0.3)
                // The newcomer now stands where the first one did.
                MoveKeyframe(0)
            }
            .onChange(of: controller?.nudges[nudge] ?? 0) { slides += 1 }
            // A change of video can bring a new button: it finishes what the last one was clicked for.
            .task {
                guard let at = controller?.nudgedAt[nudge], at.timeIntervalSinceNow > -0.5 else { return }
                slides += 1
            }
        }
    }
}

/// The player's buttons: plain, and they give under the click.
struct PlayerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(PressResponse(pressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == PlayerButtonStyle {
    static var playerControl: PlayerButtonStyle { PlayerButtonStyle() }
}

/// For the player's button styles. Only the button redraws, and only as it's pressed.
struct PressResponse: ViewModifier {
    let pressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            // Only these two move with this animation. `.animation(value:)` would take the button's
            // place too: a click that also moves it (Comments opening its panel) sent it there on
            // its own, ahead of everything around it.
            .animation(reduceMotion ? nil : .snappy(duration: 0.15)) {
                $0.scaleEffect(pressed && !reduceMotion ? 0.86 : 1)
                    .opacity(!isEnabled ? 0.4 : pressed ? 0.6 : 1)
            }
    }
}
