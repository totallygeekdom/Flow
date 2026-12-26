import SwiftUI
import FlowCore

/// The floating mini player, ported from Android Flow's (`DraggablePlayerGestureHandler` and
/// `DraggablePlayerDragMath`): video only, controls on top and a thin progress line.
///
/// - Click: back to the video page. Double-click: wide size and back.
/// - Drag: moves freely, then settles in a corner (a drag or flick of 15% of the way is
///   enough to switch sides).
/// - Drag or flick it off the left or right edge to tuck it away; click the tab to bring it back.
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

    private enum TuckSide { case left, right }

    private static let margin: CGFloat = 16
    private var margin: CGFloat { Self.margin }
    private let handleWidth: CGFloat = 22
    // Android's thresholds, in points.
    private let cornerSwitchFraction: CGFloat = 0.15
    private let velocityProjection: CGFloat = 0.3
    private let flingVelocity: CGFloat = 900

    @Environment(PlayerController.self) private var controller
    @Environment(AppState.self) private var appState
    @State private var isHovering = false
    @State private var tucked: TuckSide?
    @State private var drag = CGSize.zero
    @State private var isCloseArmed = false
    @AppStorage("miniPlayerCorner") private var cornerRaw = Corner.bottomTrailing.rawValue
    /// Android's Small / Normal / Large (`mini_player_scale`, default 0.45).
    @AppStorage("miniPlayerScale") private var scale = 0.45
    /// Android's "show skip controls on the mini player" (default off).
    @AppStorage("miniPlayerShowSkipControls") private var showSkip = false
    @AppStorage("skipSeconds") private var skipSeconds = 10

    private var corner: Corner { Corner(rawValue: cornerRaw) ?? .bottomTrailing }
    private var width: CGFloat { Self.restingWidth(scale: scale, wide: appState.isMiniPlayerWide) }
    private var height: CGFloat { width * 9 / 16 }

    var body: some View {
        if controller.showsMiniPlayer, let video = controller.info?.video {
            GeometryReader { container in
                let base = center(of: corner, in: container.size)
                let x = tucked.map { $0 == .left ? -width / 2 : container.size.width + width / 2 } ?? base.x
                ZStack {
                    card(video)
                        .gesture(dragGesture(in: container.size))
                        .position(x: x + drag.width, y: base.y + drag.height)
                    if let tucked {
                        handle(tucked)
                            .position(
                                x: tucked == .left ? handleWidth / 2 : container.size.width - handleWidth / 2,
                                y: base.y
                            )
                    }
                }
            }
            .background(PlayerKeys(controller: controller, appState: appState, videoID: nil))
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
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
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { value in
                drag = value.translation
                let y = center(of: corner, in: container).y + value.translation.height
                isCloseArmed = y > container.height - margin
            }
            .onEnded { value in
                isCloseArmed = false
                release(translation: value.translation, velocity: value.velocity, in: container)
            }
    }

    private func release(translation: CGSize, velocity: CGSize, in container: CGSize) {
        let from = corner
        let origin = center(of: from, in: container)
        let now = CGPoint(x: origin.x + translation.width, y: origin.y + translation.height)

        // Off the bottom, or flicked down from a bottom corner: close.
        let flungDown = !from.isTop && velocity.height > flingVelocity && velocity.height > abs(velocity.width) * 2
        if now.y > container.height - margin || flungDown {
            drag = .zero
            controller.stop()
            return
        }

        // Past a side edge by half its width (or flicked sideways off its own side): tuck away.
        let sideways = abs(velocity.width) > abs(velocity.height) * 3
        var side: TuckSide?
        if now.x > container.width - margin { side = .right }
        else if now.x < margin { side = .left }
        else if sideways, velocity.width > flingVelocity, !from.isLeading { side = .right }
        else if sideways, velocity.width < -flingVelocity, from.isLeading { side = .left }

        let projectedX = translation.width + velocity.width * velocityProjection
        let projectedY = translation.height + velocity.height * velocityProjection
        let switchX = (container.width - width - margin * 2) * cornerSwitchFraction
        let switchY = (container.height - height - margin * 2) * cornerSwitchFraction
        var leading = from.isLeading
        var top = from.isTop
        if from.isLeading, projectedX > switchX { leading = false }
        if !from.isLeading, projectedX < -switchX { leading = true }
        if from.isTop, projectedY > switchY { top = false }
        if !from.isTop, projectedY < -switchY { top = true }
        if let side { leading = side == .left }

        let target = Corner(isLeading: leading, isTop: top)
        let destination = center(of: target, in: container)
        // Re-anchor without a jump, then glide.
        let restX = side.map { $0 == .left ? -width / 2 : container.width + width / 2 } ?? destination.x
        cornerRaw = target.rawValue
        tucked = side
        drag = CGSize(width: now.x - restX, height: now.y - destination.y)
        withAnimation(.spring(duration: 0.35, bounce: 0.2)) { drag = .zero }
    }

    private func handle(_ side: TuckSide) -> some View {
        Button {
            withAnimation(.spring(duration: 0.35, bounce: 0.2)) { tucked = nil }
        } label: {
            Image(systemName: side == .left ? "chevron.right" : "chevron.left")
                .font(.system(size: 12, weight: .bold))
                .frame(width: handleWidth, height: 56)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .tooltip("Show the mini player")
        .clickable()
    }

    // MARK: The card

    private func card(_ video: Video) -> some View {
        ZStack {
            PlayerSurface(playerController: controller, ownsPictureInPicture: false)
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
        .help("\(video.title) · click to return, drag to move")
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
            .padding(10)
            if showSkip {
                HStack(spacing: width * 0.3) {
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
            .padding(10)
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
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .tooltip(help)
        .clickable()
    }
}
