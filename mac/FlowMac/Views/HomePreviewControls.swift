import FlowCore
import SwiftUI

/// Android's controls on a playing preview: mute and captions at the top, a seek bar along the
/// bottom with a picture of where you're dragging to, the time left, and the captions themselves.
/// Android's double tap to seek isn't here: on the Mac a click opens the video straight away.
struct HomePreviewControls: View {
    let preview: HomePreviewModel
    /// Changes whenever the mouse moves over the card.
    let touches: Int

    @State private var scrub: Double?
    @State private var idle = false
    @State private var clicks = 0

    private var shownTime: Double { scrub ?? preview.position }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let text = preview.caption {
                CaptionText(text: text, scale: 0.6)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 30)
                    .allowsHitTesting(false)
            }
            VStack(alignment: .trailing, spacing: 4) {
                if scrub == nil { badge }
                if preview.duration > 0 {
                    SlimSlider(
                        label: "Preview position",
                        value: Binding(get: { shownTime }, set: { scrub = $0 }),
                        range: 0...preview.duration,
                        onEditingChanged: { editing in
                            if !editing, let target = scrub {
                                preview.seek(to: target)
                                scrub = nil
                                clicks += 1
                            }
                        }
                    )
                    .overlay(alignment: .top) { scrubPicture }
                    .padding(.horizontal, 8)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .overlay(alignment: .topTrailing) { buttons }
        // The captions button hides 3 seconds after the last touch.
        .task(id: [touches, clicks]) {
            idle = false
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            idle = true
        }
    }

    private var badge: some View {
        HStack(spacing: 6) {
            if preview.isBuffering { ProgressView().controlSize(.mini) }
            // Rounded up, so it never reads 0:00 while the video still plays.
            Text(Video.format(seconds: max(preview.duration - shownTime, 0).rounded(.up)) ?? "0:00")
                .font(.caption2.monospacedDigit().weight(.semibold))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 4))
                .foregroundStyle(.white)
        }
        .padding(.trailing, 6)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var scrubPicture: some View {
        if let scrub, let storyboard = preview.storyboard {
            GeometryReader { geometry in
                let width: CGFloat = 112
                let x = geometry.size.width * scrub / max(preview.duration, 1)
                Group {
                    if let tile = storyboard.frame(at: scrub, targetWidth: 112),
                       let picture = StorySheets.shared.picture(tile) {
                        Image(decorative: picture, scale: 1).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Color.black.opacity(0.6)
                    }
                }
                .frame(width: width, height: width * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .offset(x: min(max(x - width / 2, 0), max(geometry.size.width - width, 0)), y: -width * 9 / 16 - 4)
            }
            .allowsHitTesting(false)
        }
    }

    private var buttons: some View {
        VStack(spacing: 6) {
            button(preview.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                   help: preview.isMuted ? "Unmute preview" : "Mute preview") { preview.toggleMute() }
            if preview.hasCaptions && (!idle || scrub != nil) {
                button(preview.captionsOn ? "captions.bubble.fill" : "captions.bubble",
                       help: preview.captionsOn ? "Turn off captions" : "Turn on captions") { preview.toggleCaptions() }
            }
        }
        .padding(6)
    }

    private func button(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button {
            clicks += 1
            action()
        } label: {
            Image(systemName: symbol)
                .frame(width: 26, height: 26)
                .background(.black.opacity(0.6), in: Circle())
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .hoverHelp(help)
        .accessibilityLabel(help)
    }
}
