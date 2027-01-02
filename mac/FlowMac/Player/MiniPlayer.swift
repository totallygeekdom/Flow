import SwiftUI
import FlowCore

/// The floating mini player, ported from Android Flow's (`DraggablePlayerGestureHandler` and
/// `DraggablePlayerDragMath`): video only, controls on top and a thin progress line.
///
/// - Click: back to the video page. Double-click: wide size and back.
/// - Drag: moves freely, then settles in a corner (a drag or flick of 15% of the way is
///   enough to switch sides).
/// - Drag, flick or two-finger swipe it off the left or right edge to tuck it away, as with macOS's
///   Picture in Picture: the picture blurs on the way and a tab joined to it stays on screen. Click
///   the tab, or pull it back, to bring it back.
/// - Drag it off the bottom (or flick down from a bottom corner) to close it.
///
/// On a Mac the controls show while the pointer is over it, where Android shows them always.
struct MiniPlayer: View {
    private enum Corner: String {
        case topLeading, topTrailing, bottomLeading, bottomTrailing
        init(isLeading: Bool, isTop: Bool) {
            switch (isTop, isLeading) {
            case (true, true): self = .topLeading
            case (true, false): self = .topTrailing
            case (false, true): self = .bottomLeading
            case (false, false): self = .bottomTrailing
            }
        }
        var isLeading: Bool { self == .topLeading || self == .bottomLeading }
        var isTop: Bool { self == .topLeading || self == .topTrailing }
    }

    private static let margin: CGFloat = 16
    private var margin: CGFloat { Self.margin }
    private let tabWidth: CGFloat = 20
    private static let space = "miniPlayer"
    /// Picture in Picture glides to the side and back, without a bounce.
    private static let tucking = Animation.spring(duration: 0.45, bounce: 0)
    // Android's thresholds, in points.
    private let cornerSwitchFraction: CGFloat = 0.15
    private let velocityProjection: CGFloat = 0.3
    private let flingVelocity: CGFloat = 900

    @Environment(PlayerController.self) private var controller
    @Environment(AppState.self) private var appState
    @State private var isHovering = false
    @State private var tucked: MiniTuck.Side?
    /// How far the picture looks hidden, from 0 to 1 (blur and tab), and towards which side.
    @State private var hidden = 0.0
    @State private var hiddenSide = MiniTuck.Side.right
    @State private var isOverTab = false
    @State private var swipe = Swipe()
    @State private var drag = CGSize.zero
    @State private var isCloseArmed = false
    @AppStorage("miniPlayerCorner", store: .standard) private var cornerRaw = Corner.bottomTrailing.rawValue
    /// Android's Small / Normal / Large (`mini_player_scale`, default 0.45).
    @AppStorage("miniPlayerScale") private var scale = 0.45
    /// Android's "show skip controls on the mini player" (default off).
    @AppStorage("miniPlayerShowSkipControls") private var showSkip = false
    @AppStorage("skipSeconds", store: .standard) private var skipSeconds = 10

    private var corner: Corner { Corner(rawValue: cornerRaw) ?? .bottomTrailing }
    private var width: CGFloat { Self.restingWidth(scale: scale, wide: appState.isMiniPlayerWide) }
    private var height: CGFloat { width * 9 / 16 }

    var body: some View {
        if controller.showsMiniPlayer(in: appState), let video = controller.info?.video {
            GeometryReader { container in
                let base = center(of: corner, in: container.size)
                let x = tucked.map {
                    CGFloat(MiniTuck.restX($0, width: width, container: container.size.width))
                } ?? base.x
                card(video)
                    .gesture(dragGesture(in: container.size))
                    .modifier(Tucking(x: x + drag.width, y: base.y + drag.height, off: hidden,
                                      side: hiddenSide, keepsTab: tucked != nil) { side, off in
                        tab(side, video: video, off: off, in: container.size)
                    })
                    .onChange(of: container.size, initial: true) { swipe.container = container.size }
            }
            .coordinateSpace(.named(Self.space))
            // Tucked past the left side, it goes out of sight rather than over the sidebar.
            .clipped()
            .background(PlayerKeys(controller: controller, appState: appState, videoID: nil))
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .onAppear { watchSwipes() }
            .onDisappear { stopWatchingSwipes() }
        }
    }

    /// Where the picture is, and how hidden it looks: it blurs, and a tab joined to its inner edge
    /// shows. Animatable, so both follow the picture as it glides.
    private struct Tucking<Tab: View>: ViewModifier, Animatable {
        var x: CGFloat
        var y: CGFloat
        var off: Double
        let side: MiniTuck.Side
        /// A tucked picture keeps its tab while it's dragged by it, or the drag would end with it.
        let keepsTab: Bool
        let tab: (MiniTuck.Side, Double) -> Tab

        var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, Double> {
            get { AnimatablePair(AnimatablePair(x, y), off) }
            set { (x, y, off) = (newValue.first.first, newValue.first.second, newValue.second) }
        }

        func body(content: Content) -> some View {
            content
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(.ultraThinMaterial)
                        .opacity(min(off * 1.5, 1))
                        .allowsHitTesting(false)
                }
                .overlay(alignment: side == .right ? .leading : .trailing) {
                    if off > 0 || keepsTab { tab(side, keepsTab ? 1 : off) }
                }
                .position(x: x, y: y)
        }
    }

    /// The tab on the picture's inner edge: see-through, coloured by the video, a thin tall chevron.
    private func tab(_ side: MiniTuck.Side, video: Video, off: Double, in container: CGSize) -> some View {
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: side == .right ? 9 : 0, bottomLeadingRadius: side == .right ? 9 : 0,
            bottomTrailingRadius: side == .left ? 9 : 0, topTrailingRadius: side == .left ? 9 : 0
        )
        let height = min(100, self.height * 0.46)
        return Image(systemName: side == .right ? "chevron.compact.left" : "chevron.compact.right")
            .font(.system(size: 28, weight: .regular))
            .foregroundStyle(.white.opacity(0.75))
            .frame(width: tabWidth, height: height)
            .background {
                ZStack {
                    AsyncImage(url: video.thumbnailURL) { image in
                        image.resizable().aspectRatio(contentMode: .fill).blur(radius: 14)
                    } placeholder: {
                        Color.black
                    }
                    .frame(width: tabWidth, height: height)
                    .opacity(0.55)
                    Rectangle().fill(.ultraThinMaterial)
                }
                .clipShape(shape)
            }
            .contentShape(Rectangle())
            .offset(x: side == .right ? -tabWidth : tabWidth)
            .opacity(min(off * 4, 1))
            .onTapGesture {
                drag = CGSize(width: 0, height: 0)
                withAnimation(Self.tucking) {
                    tucked = nil
                    hidden = 0
                }
            }
            .gesture(dragGesture(in: container))
            .onHover { isOverTab = $0 }
            .onDisappear { isOverTab = false }
            .hoverHelp("Show the mini player")
            .pointerStyle(.columnResize)
    }

    private func center(of corner: Corner, in container: CGSize) -> CGPoint {
        let frame = Self.restingFrame(in: container, corner: corner.rawValue, scale: scale,
                                      wide: appState.isMiniPlayerWide)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    private static func restingWidth(scale: Double, wide: Bool) -> CGFloat {
        (320 * CGFloat(scale) / 0.45) * (wide ? 1.5 : 1)
    }

    /// Where the mini player rests, also the end of the video's shrink from its page.
    static func restingFrame(in container: CGSize, corner raw: String, scale: Double, wide: Bool) -> CGRect {
        let corner = Corner(rawValue: raw) ?? .bottomTrailing
        let width = restingWidth(scale: scale, wide: wide)
        let height = width * 9 / 16
        return CGRect(x: corner.isLeading ? margin : container.width - margin - width,
                      y: corner.isTop ? margin : container.height - margin - height,
                      width: width, height: height)
    }

    // MARK: Dragging

    private func dragGesture(in container: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.space))
            .onChanged { value in
                drag = value.translation
                // As macOS does it, hiding goes by how near the pointer is to a side, wherever
                // the picture was taken hold of.
                let near = MiniTuck.pointer(x: value.location.x, container: container.width)
                hidden = near.fraction
                if near.fraction > 0 { hiddenSide = near.side }
                let y = center(of: corner, in: container).y + value.translation.height
                isCloseArmed = y > container.height - margin
            }
            .onEnded { value in
                isCloseArmed = false
                release(translation: value.translation, velocity: value.velocity,
                        pointer: value.location.x, in: container)
            }
    }

    /// `pointer` is where the drag let go; a two-finger swipe has none and goes by the picture.
    private func release(translation: CGSize, velocity: CGSize, pointer: CGFloat? = nil,
                         in container: CGSize) {
        let from = corner
        let was = tucked
        var origin = center(of: from, in: container)
        if let was { origin.x = MiniTuck.restX(was, width: width, container: container.width) }
        let now = CGPoint(x: origin.x + translation.width, y: origin.y + translation.height)

        // Off the bottom, or flicked down from a bottom corner: close.
        let flungDown = !from.isTop && velocity.height > flingVelocity && velocity.height > abs(velocity.width) * 2
        if now.y > container.height - margin || flungDown {
            drag = .zero
            tucked = nil
            hidden = 0
            controller.stop()
            return
        }

        // Let go with the pointer at a side (a swipe: past it by half the width), or flicked
        // sideways off its own side: tuck away. Already tucked, it stays so unless pulled back.
        let sideways = abs(velocity.width) > abs(velocity.height) * 3
        var side: MiniTuck.Side?
        let near = pointer.map { MiniTuck.pointer(x: $0, container: container.width) }
        if let near, MiniTuck.tucks(near.fraction) {
            side = near.side
        } else if let was {
            let out = pointer == nil
                ? MiniTuck.pullsOut(was, translation: translation.width, velocity: velocity.width, width: width)
                : MiniTuck.dragsOut(was, translation: translation.width, velocity: velocity.width)
            side = out ? nil : was
        } else if pointer == nil, now.x > container.width - margin { side = .right }
        else if pointer == nil, now.x < margin { side = .left }
        else if sideways, velocity.width > flingVelocity, !from.isLeading { side = .right }
        else if sideways, velocity.width < -flingVelocity, from.isLeading { side = .left }

        let projectedX = translation.width + velocity.width * velocityProjection
        let projectedY = translation.height + velocity.height * velocityProjection
        let switchX = (container.width - width - margin * 2) * cornerSwitchFraction
        let switchY = (container.height - height - margin * 2) * cornerSwitchFraction
        var leading = from.isLeading
        var top = from.isTop
        if was == nil, from.isLeading, projectedX > switchX { leading = false }
        if was == nil, !from.isLeading, projectedX < -switchX { leading = true }
        if from.isTop, projectedY > switchY { top = false }
        if !from.isTop, projectedY < -switchY { top = true }
        if let side { leading = side == .left }

        let target = Corner(isLeading: leading, isTop: top)
        let destination = center(of: target, in: container)
        // Re-anchor without a jump, then glide.
        let restX = side.map {
            CGFloat(MiniTuck.restX($0, width: width, container: container.width))
        } ?? destination.x
        cornerRaw = target.rawValue
        // The picture is about to leave the pointer, and no "exited" will say so.
        isHovering = false
        isOverTab = false
        tucked = side
        if let side { hiddenSide = side }
        drag = CGSize(width: now.x - restX, height: now.y - destination.y)
        let toOrFromSide = side != nil || was != nil
        withAnimation(toOrFromSide ? Self.tucking : .spring(duration: 0.35, bounce: 0.2)) {
            drag = .zero
            hidden = side == nil ? 0 : 1
        }
    }

    // MARK: Two-finger swipes

    /// A two-finger swipe over the mini player moves it, as it does Picture in Picture.
    private final class Swipe {
        var monitor: Any?
        var container = CGSize.zero
        var isMoving = false
        /// The latest scroll gesture began on the mini player, so all of it is the player's.
        var isOurs = false
        /// The picture's AppKit view, to ask where it is.
        weak var picture: NSView?
        var total = CGSize.zero
        var velocity = CGSize.zero
        var time: TimeInterval = 0
    }

    private func watchSwipes() {
        appState.miniPlayerTakesScroll = { takes($0) }
        guard swipe.monitor == nil else { return }
        swipe.monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { event in
            followSwipe(event) ? nil : event
        }
    }

    private func stopWatchingSwipes() {
        if let monitor = swipe.monitor { NSEvent.removeMonitor(monitor) }
        swipe.monitor = nil
        swipe.isMoving = false
        swipe.isOurs = false
        appState.miniPlayerTakesScroll = nil
    }

    /// True when a scroll event is the mini player's: its gesture started on it.
    private func takes(_ event: NSEvent) -> Bool {
        if event.momentumPhase != [] { return swipe.isOurs }
        if event.phase == [] || event.phase == .mayBegin || event.phase == .began { return isOver(event) }
        return swipe.isOurs
    }

    /// Asked of where the picture is now, not of hovering: AppKit says nothing when a view moves
    /// away from under a still pointer, as this one does when it's let go.
    private func isOver(_ event: NSEvent) -> Bool {
        guard let view = swipe.picture, view.window === event.window else { return false }
        let point = view.convert(event.locationInWindow, from: nil)
        guard let tucked else { return view.bounds.contains(point) }
        // Tucked, only the tab beside its inner edge is on screen.
        let x = tucked == .right ? -tabWidth : view.bounds.width
        let tall = min(100, height * 0.46)
        return CGRect(x: x, y: view.bounds.midY - tall / 2, width: tabWidth, height: tall).contains(point)
    }

    /// True when the event moved the mini player, so the page under it mustn't scroll too.
    private func followSwipe(_ event: NSEvent) -> Bool {
        // The glide after a swipe belongs to it, wherever the pointer is by then.
        if event.momentumPhase != [] { return swipe.isOurs }
        if event.phase == .began {
            swipe.isOurs = isOver(event) && event.hasPreciseScrollingDeltas
            swipe.isMoving = swipe.isOurs
            swipe.total = .zero
            swipe.velocity = .zero
            swipe.time = event.timestamp
        }
        guard swipe.isMoving else { return false }
        // Follow the fingers whichever way scrolling is set.
        let sign: CGFloat = event.isDirectionInvertedFromDevice ? 1 : -1
        let step = CGSize(width: sign * event.scrollingDeltaX, height: sign * event.scrollingDeltaY)
        let elapsed = event.timestamp - swipe.time
        if elapsed > 0, step != .zero {
            swipe.velocity = CGSize(width: step.width / elapsed, height: step.height / elapsed)
        }
        swipe.time = event.timestamp
        swipe.total.width += step.width
        swipe.total.height += step.height
        if event.phase == .ended || event.phase == .cancelled {
            swipe.isMoving = false
            release(translation: swipe.total, velocity: swipe.velocity, in: swipe.container)
        } else {
            drag = swipe.total
            // The pointer stays put during a swipe, so the picture's own place says how hidden it is.
            let x = (tucked.map { CGFloat(MiniTuck.restX($0, width: width, container: swipe.container.width)) }
                     ?? center(of: corner, in: swipe.container).x) + swipe.total.width
            hidden = MiniTuck.offFraction(x: x, width: width, container: swipe.container.width)
            if hidden > 0 { hiddenSide = x < swipe.container.width / 2 ? .left : .right }
        }
        return true
    }

    // MARK: The card

    private func card(_ video: Video) -> some View {
        ZStack {
            PlayerSurface(playerController: controller, ownsPictureInPicture: false)
            EndPicture()
            if controller.isLoading { ProgressView().controlSize(.small) }
            if let countdown = controller.countdown {
                countdownCard(countdown)
            } else if isHovering {
                controls
            }
            if isCloseArmed {
                Color.black.opacity(0.55)
                Image(systemName: "xmark").font(.system(size: 28, weight: .bold)).foregroundStyle(.white)
            }
        }
        .frame(width: width, height: height)
        .overlay(alignment: .bottomLeading) {
            Rectangle()
                .fill(.tint)
                .frame(width: width * (controller.duration > 0 ? min(controller.currentTime / controller.duration, 1) : 0), height: 2)
        }
        .background(.black)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { withAnimation(.spring(duration: 0.3)) { appState.isMiniPlayerWide.toggle() } }
        .onTapGesture { appState.openFromMiniPlayer(video) }
        // SwiftUI's onHover doesn't fire over the video layer; track the mouse in AppKit.
        .background(MouseMoveTracker(onMove: { isHovering = true }, onExit: { isHovering = false }))
        .background(PictureFinder { swipe.picture = $0 })
        .hoverHelp("\(video.title) · click to return, drag to move")
        .clickable()
    }

    private var controls: some View {
        ZStack {
            Color.black.opacity(0.25)
            VStack {
                HStack {
                    // Android: Replay once the video has finished.
                    iconButton(controller.hasEnded ? "arrow.counterclockwise" : controller.isPlaying ? "pause.fill" : "play.fill",
                               size: 20,
                               help: controller.hasEnded ? "Replay" : controller.isPlaying ? "Pause" : "Play") {
                        controller.togglePlayPause()
                    }
                    Spacer()
                    iconButton("xmark", size: 13, help: "Close") { controller.stop() }
                }
                Spacer()
            }
            .padding(5)
            if showSkip {
                HStack(spacing: width * 0.3 - 10) {
                    iconButton("gobackward.\(skipSeconds)", size: 20, help: "Back \(skipSeconds) Seconds") { controller.skipBack() }
                    iconButton("goforward.\(skipSeconds)", size: 20, help: "Forward \(skipSeconds) Seconds") { controller.skipForward() }
                }
            }
        }
    }

    /// Android's mini player countdown: the next video's picture, the seconds left, Cancel, and a
    /// ring around Play now.
    private func countdownCard(_ countdown: AutoplayCountdown) -> some View {
        ZStack {
            AsyncImage(url: countdown.next.thumbnailURL) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Color.black
            }
            .frame(width: width, height: height)
            .clipped()
            Color.black.opacity(0.6)
            VStack {
                HStack {
                    Text("Next in \(countdown.remaining)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white)
                    Spacer()
                    iconButton("xmark", size: 13, help: "Cancel") { controller.cancelCountdown() }
                }
                Spacer()
            }
            .padding(5)
            ZStack {
                Circle().stroke(.white.opacity(0.3), lineWidth: 3)
                Circle()
                    .trim(from: 0, to: 1 - Double(countdown.remaining) / Double(max(countdown.total, 1)))
                    .stroke(.tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.3), value: countdown.remaining)
                iconButton("forward.end.fill", size: 16, help: "Play now") { controller.skipCountdown() }
            }
            .frame(width: 46, height: 46)
        }
    }

    private func iconButton(_ symbol: String, size: CGFloat, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .symbolSwap(symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .padding(6)
                .background(.black.opacity(0.45), in: Circle())
                // Takes clicks a little past the circle that's drawn.
                .padding(5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.playerControl)
        .tooltip(help)
        .clickable()
    }
}

/// Hands over the AppKit view laid out where the picture is.
private struct PictureFinder: NSViewRepresentable {
    let found: (NSView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = ClickThrough()
        found(view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { found(view) }

    private final class ClickThrough: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
