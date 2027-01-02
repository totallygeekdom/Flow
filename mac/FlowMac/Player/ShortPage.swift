import SwiftUI
import FlowCore
import os

/// One Short: the video (or its thumbnail until it's the active one) in a 9:16 frame, with the
/// seek bar over the bottom. The channel, title and sound stand to the left of the video, as on
/// YouTube's website; a page too narrow for that has them over the video, as Android does.
///
/// Click plays and pauses, double click likes, and holding plays at 2x.
struct ShortPage: View {
    let video: Video
    let info: ShortInfo?
    let isActive: Bool
    let isBoosting: Bool
    let size: CGSize
    let like: () -> Void
    let boost: (Bool) -> Void
    let showDescription: () -> Void

    @Environment(PlayerController.self) private var controller
    /// The play or pause picture shown for a moment after a click.
    @State private var flash: String?
    @State private var flashCount = 0
    /// So letting go after holding doesn't also count as a click.
    @State private var boostEnded = Date.distantPast

    private var poster: some View {
        AsyncImage(url: video.thumbnailURL) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Color.black
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    /// Android's "Shorts Picture-in-Picture", off by default.
    @AppStorage("shortsPipEnabled") private var shortsPip = false
    @AppStorage("appPalette") private var palette = "SYSTEM"
    @AppStorage("videoAmbientModeEnabled") private var ambientMode = false
    /// Android's "Shorts player UI".
    @AppStorage("shortsPlayerUiMode") private var playerUI = "DEFAULT"
    private static let log = Logger(subsystem: "io.github.aedev.flow.mac", category: "shorts")
    /// The title, channel and timeline with their padding.
    @State private var textHeight: CGFloat = 0

    var body: some View {
        // The buttons keep their room at the right: a narrow page makes the Short smaller rather
        // than lay them across its edge.
        let width = max(min((size.height - 32) * 9 / 16, size.width - 96), 0)
        let height = width * 16 / 9
        // The room on each side of the centred video, and the column of text that goes in the left
        // one. Short of room there, the video moves right, as far as the buttons on that side allow,
        // and left of centre when the buttons need it.
        let side = (size.width - width) / 2
        let shift = min(max(272 - side, 0), side - 80)
        let beside = side + shift >= 200
        let column = min(side + shift - 32, 360)
        // A narrow column has no room for Subscribe beside the channel's name.
        let stacked = (beside ? column : width) < 280
        ZStack(alignment: .bottomLeading) {
            picture
            status
            if isActive && controller.hasEnded {
                Button {
                    controller.togglePlayPause()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.title)
                        .frame(width: 56, height: 56)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel("Replay")
                .tooltip("Replay")
                .clickable()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            // Over the picture the words need a shade behind them to be read.
            if !beside {
                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                    .frame(height: textHeight + 48)
                    .allowsHitTesting(false)
            }
            VStack(alignment: .leading, spacing: 6) {
                if !beside { metadata(titleLines: 2, stacked: false, overPicture: true) }
                if isActive && controller.duration > 0 {
                    SlimSlider(
                        label: "Position",
                        value: Binding(get: { controller.currentTime }, set: { controller.seek(to: $0) }),
                        range: 0...controller.duration,
                        // Android's seek bar is the theme's colour.
                        activeColor: ThemePalette.tint(for: palette) ?? .accentColor
                    )
                    .frame(height: 16)
                }
            }
            .foregroundStyle(.white)
            .shadow(radius: 4)
            .padding(16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { textHeight = $0 }
        }
        .animation(.easeOut(duration: 0.2), value: controller.hasShownFrames)
        .frame(width: width, height: height)
        // Text that comes to lie over the video as it narrows starts in its place on it, instead of
        // sliding in from beside it, cut off at the edge.
        .geometryGroup()
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .offset(x: beside ? shift : min(shift, 0))
        .frame(width: size.width, height: size.height)
        .overlay(alignment: .bottomLeading) {
            if beside {
                VStack(alignment: .leading, spacing: 6) {
                    metadata(titleLines: 6, stacked: stacked, overPicture: false)
                }
                    .foregroundStyle(.white)
                    .shadow(radius: 4)
                    .frame(width: column, alignment: .leading)
                    // The page behind is dark in either theme.
                    .environment(\.colorScheme, .dark)
                    // 16 from the video, level with its bottom edge.
                    .padding(.leading, side + shift - column - 16)
                    .padding(.bottom, 16)
                    // Coming back, it waits for the page to settle: faded in at once, it rode the
                    // closing panel's slide in from under the sidebar.
                    .transition(.asymmetric(insertion: .opacity.animation(.easeIn(duration: 0.2).delay(0.35)),
                                            removal: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: beside)
    }

    private var picture: some View {
        ZStack {
            if isActive {
                // Ambient mode: what a square or wide Short leaves empty shows the glow behind,
                // as on Android, instead of black bars.
                PlayerSurface(playerController: controller, ownsPictureInPicture: shortsPip, watchesWindow: true,
                              clearBackground: ambientMode)
                    // 16 of the height is padding above the channel; Android leaves 8.
                    .overlay { CaptionLayer(controlsVisible: false, above: textHeight - 8) }
                // Android's poster stays over the player until frames are really playing, so there's
                // no flash of the previous Short or of a differently framed picture.
                if !controller.hasShownFrames { poster.transition(.opacity) }
            } else {
                poster
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { if isActive { like() } }
        .onTapGesture { click() }
        .onLongPressGesture(minimumDuration: 0.4) {
            if isActive { boost(true) }
        } onPressingChanged: { pressing in
            if !pressing, isBoosting {
                boostEnded = .now
                boost(false)
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        if isActive && controller.isLoading {
            ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if isActive, let message = controller.errorMessage {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle").font(.system(size: 32))
                Text(message).multilineTextAlignment(.center)
                Button("Try Again") { Task { await controller.play(video) } }
                    .emptyStateButton()
            }
            .foregroundStyle(.white)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if isActive, let flash {
            Image(systemName: flash)
                .font(.system(size: 44))
                .foregroundStyle(.white.opacity(0.85))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
        }
        if isActive && isBoosting {
            Text("2x")
                .font(.headline)
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.black.opacity(0.6), in: Capsule())
                .padding(.top, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func metadata(titleLines: Int, stacked: Bool, overPicture: Bool) -> some View {
        // Over the picture Android's smaller controls leave the channel's name its room.
        let form: SubscribeButton.Form = !overPicture ? .full : playerUI == "SIMPLE" ? .square : .bell
        if !video.channelName.isEmpty {
            HStack(spacing: 8) {
                VideoChannelAvatar(video: video, size: 28)
                if let channelId = video.channelId {
                    NavigationLink(value: Channel(id: channelId, name: video.channelName)) {
                        Text(video.channelName).font(.headline).lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .clickable()
                    if !stacked { subscribe(channelId, form: form) }
                } else {
                    Text(video.channelName).font(.headline)
                }
            }
        }
        if stacked, let channelId = video.channelId, !video.channelName.isEmpty {
            subscribe(channelId, form: form)
        }
        if !video.title.isEmpty {
            Button(action: showDescription) {
                Text(video.title).font(.callout).lineLimit(titleLines).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(.plain)
            .clickable()
        }
        if !details.isEmpty {
            Text(details).font(.caption)
        }
        if let linked = info?.linkedVideo {
            VideoLink(linked) {
                SwiftUI.Label(linked.title.isEmpty ? "Watch the full video" : linked.title, systemImage: "play.rectangle")
                    .font(.caption)
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.5), in: Capsule())
            }
            .buttonStyle(.plain)
            .clickable()
        }
        if let sound = info?.sound, !sound.isEmpty {
            SwiftUI.Label(sound, systemImage: "music.note").font(.caption).lineLimit(1)
        }
    }

    private func subscribe(_ channelId: String, form: SubscribeButton.Form) -> some View {
        SubscribeButton(channel: Channel(id: channelId, name: video.channelName, thumbnailURL: video.channelThumbnailURL),
                        form: form, tint: ThemePalette.tint(for: palette) ?? .accentColor)
            .controlSize(.small)
    }

    /// "1.2M views · 3 days ago"
    private var details: String {
        var parts: [String] = []
        if let views = video.viewCount { parts.append("\(views.formatted(.number.notation(.compactName))) views") }
        if let published = video.publishedText { parts.append(published) }
        return parts.joined(separator: " · ")
    }

    private func click() {
        // To find why a click doesn't pause with comments open: whether it arrives, and what follows.
        Self.log.notice("""
            click on a Short: active \(isActive), playing \(controller.isPlaying), width \(size.width)
            """)
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            Self.log.notice("after the click: playing \(controller.isPlaying)")
        }
        guard isActive, Date.now.timeIntervalSince(boostEnded) > 0.3 else { return }
        flash = controller.isPlaying ? "pause.fill" : "play.fill"
        controller.togglePlayPause()
        flashCount += 1
        let count = flashCount
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if count == flashCount { flash = nil }
        }
    }
}
