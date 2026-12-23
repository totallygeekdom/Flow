import SwiftUI
import FlowCore

/// The small floating player that keeps a video going while you browse,
/// like the mini player in Flow on Android. Click it to go back to the
/// video page; hover for play/pause and close. Drag it anywhere: on release it settles
/// into the nearest corner of the window, and stays there when the window is resized.
struct MiniPlayer: View {
    private enum Corner: String {
        case topLeading, topTrailing, bottomLeading, bottomTrailing
        var alignment: Alignment {
            switch self {
            case .topLeading: .topLeading
            case .topTrailing: .topTrailing
            case .bottomLeading: .bottomLeading
            case .bottomTrailing: .bottomTrailing
            }
        }
        var isLeading: Bool { self == .topLeading || self == .bottomLeading }
        var isTop: Bool { self == .topLeading || self == .topTrailing }
    }

    private let margin: CGFloat = 16

    @Environment(PlayerController.self) private var controller
    @Environment(AppState.self) private var appState
    @State private var isHovering = false
    @AppStorage("skipSeconds") private var skipSeconds = 10
    @AppStorage("miniPlayerCorner") private var cornerRaw = Corner.bottomTrailing.rawValue
    /// How far the card is from its corner while you drag (or while it glides in).
    @State private var drag = CGSize.zero
    @State private var cardSize = CGSize(width: 320, height: 250)
    private var corner: Corner { Corner(rawValue: cornerRaw) ?? .bottomTrailing }

    var body: some View {
        if controller.showsMiniPlayer, let video = controller.info?.video {
            GeometryReader { container in
                ZStack(alignment: corner.alignment) {
                    Color.clear
                    card(video)
                        .padding(margin)
                        .offset(drag)
                        .gesture(dragGesture(in: container.size))
                }
            }
            // Only the card takes clicks; the rest of the overlay lets them through.
            .allowsHitTesting(true)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func dragGesture(in container: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { drag = $0.translation }
            .onEnded { value in
                // Where the card's centre is now, and which corner it's closest to.
                let old = corner
                let before = origin(of: old, in: container)
                let center = CGPoint(x: before.x + value.translation.width, y: before.y + value.translation.height)
                let new = Corner(
                    isLeading: center.x < container.width / 2,
                    isTop: center.y < container.height / 2
                )
                let after = origin(of: new, in: container)
                // Switching corners moves the anchor; keep the card where the fingers left it, then glide.
                drag = CGSize(width: center.x - after.x, height: center.y - after.y)
                cornerRaw = new.rawValue
                withAnimation(.spring(duration: 0.35, bounce: 0.2)) { drag = .zero }
            }
    }

    /// The card's centre when it sits in `corner`.
    private func origin(of corner: Corner, in container: CGSize) -> CGPoint {
        CGPoint(
            x: corner.isLeading ? margin + cardSize.width / 2 : container.width - margin - cardSize.width / 2,
            y: corner.isTop ? margin + cardSize.height / 2 : container.height - margin - cardSize.height / 2
        )
    }

    private func card(_ video: Video) -> some View {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    PlayerSurface(playerController: controller, ownsPictureInPicture: false)
                    if isHovering {
                        Color.black.opacity(0.35)
                        HStack(spacing: 28) {
                            iconButton("gobackward.\(skipSeconds)", help: "Back \(skipSeconds) Seconds") { controller.skipBack() }
                            iconButton(controller.isPlaying ? "pause.fill" : "play.fill", size: 22,
                                       help: controller.isPlaying ? "Pause" : "Play") { controller.togglePlayPause() }
                            iconButton("goforward.\(skipSeconds)", help: "Forward \(skipSeconds) Seconds") { controller.skipForward() }
                        }
                    }
                }
                .frame(width: 320, height: 180)
                .contentShape(Rectangle())
                .onTapGesture { expand(video) }
                .overlay(alignment: .topTrailing) {
                    if isHovering {
                        iconButton("xmark", size: 11, help: "Close") { controller.stop() }
                            .padding(6)
                            .background(.black.opacity(0.5), in: Circle())
                            .padding(8)
                    }
                }

                ProgressView(value: controller.duration > 0 ? min(controller.currentTime / controller.duration, 1) : 0)
                    .progressViewStyle(.linear)
                    .tint(.red)
                    .controlSize(.mini)

                VStack(alignment: .leading, spacing: 2) {
                    Text(video.title).font(.callout.weight(.semibold)).lineLimit(1)
                    Text(video.channelName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(width: 320, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { expand(video) }
            }
            // A linear ProgressView takes all the width it's offered, which
            // stretched the card across the window. Pin the whole card.
            .frame(width: 320)
            .fixedSize()
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.separator))
            .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
            // SwiftUI's onHover doesn't fire over the video layer; track the mouse in AppKit.
            .background(MouseMoveTracker(onMove: { isHovering = true }, onExit: { isHovering = false }))
            .onGeometryChange(for: CGSize.self) { $0.size } action: { cardSize = $0 }
            .help("Click to return to the video; drag to move it")
    }

    private func expand(_ video: Video) {
        appState.path.append(video)
    }

    private func iconButton(_ symbol: String, size: CGFloat = 16, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private extension MiniPlayer.Corner {
    init(isLeading: Bool, isTop: Bool) {
        switch (isTop, isLeading) {
        case (true, true): self = .topLeading
        case (true, false): self = .topTrailing
        case (false, true): self = .bottomLeading
        case (false, false): self = .bottomTrailing
        }
    }
}
