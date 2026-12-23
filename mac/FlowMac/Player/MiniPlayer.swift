import SwiftUI
import FlowCore

/// The small floating player that keeps a video going while you browse,
/// like the mini player in Flow on Android. Click it to go back to the
/// video page; hover for play/pause and close.
struct MiniPlayer: View {
    @Environment(PlayerController.self) private var controller
    @Environment(AppState.self) private var appState
    @State private var isHovering = false
    @AppStorage("skipSeconds") private var skipSeconds = 10

    var body: some View {
        if controller.showsMiniPlayer, let video = controller.info?.video {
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
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .help("Click to return to the video")
        }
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
