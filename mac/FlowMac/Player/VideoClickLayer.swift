import SwiftUI

/// What a click on the video does. A click plays or pauses at once. A double click on either side
/// jumps back or forward (Android's double-tap seek), and in the middle goes full screen. After a
/// double click, more clicks on that side within a moment add to the jump, as on Android.
struct VideoClickLayer: View {
    /// Called after a click that played or paused.
    var onPlayPause: () -> Void

    @Environment(PlayerController.self) private var controller
    @Environment(AppState.self) private var appState
    // Android's settings and defaults. 0 seconds turns double-click seek off.
    @AppStorage("doubleTapSeekSeconds", store: .standard) private var seconds = 10
    @AppStorage("doubleTapSeekZone", store: .standard) private var zone = "NORMAL"
    @AppStorage("seekIndicatorStyle", store: .standard) private var style = "DOME"

    /// The run of seeks on screen: which way, and how far so far.
    @State private var run: (forward: Bool, total: Int)?
    @State private var runTask: Task<Void, Never>?

    // Android's "hold to speed up" (2× by default; 0 turns it off).
    @AppStorage("longPressPlaybackSpeed", store: .standard) private var holdSpeed = 2.0
    @State private var isHolding = false
    @State private var holdEnded = Date.distantPast

    /// How much of the width each seek side takes.
    private var sideFraction: CGFloat { zone == "NARROW" ? 1 / 4 : 1 / 3 }

    var body: some View {
        GeometryReader { geometry in
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { location in
                    clicked(at: location.x, width: geometry.size.width)
                }
                .simultaneousGesture(hold)
                .overlay { indicator(width: geometry.size.width) }
                .overlay(alignment: .top) {
                    if isHolding {
                        Label("\(holdSpeed.formatted())×", systemImage: "forward.fill")
                            .font(.callout.weight(.semibold))
                            .pill()
                            .foregroundStyle(.white)
                            .padding(.top, 56)
                            .allowsHitTesting(false)
                    }
                }
        }
    }

    /// Press and hold to play faster until you let go.
    private var hold: some Gesture {
        LongPressGesture(minimumDuration: 0.4)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                guard case .second = value, !isHolding, holdSpeed > 0, controller.isPlaying else { return }
                isHolding = true
                controller.setSpeedBoost(true, speed: Float(holdSpeed))
            }
            .onEnded { _ in
                guard isHolding else { return }
                isHolding = false
                holdEnded = Date()
                controller.setSpeedBoost(false)
            }
    }

    private func clicked(at x: CGFloat, width: CGFloat) {
        // Letting go after a hold isn't a click.
        if isHolding || Date().timeIntervalSince(holdEnded) < 0.3 { return }
        // 1 for a single click, 2 for the second of a double click, and so on.
        let clicks = NSApp.currentEvent?.clickCount ?? 1
        let forward: Bool? = x < width * sideFraction ? false : x > width * (1 - sideFraction) ? true : nil

        if let forward, seconds > 0, run?.forward == forward {
            seek(forward: forward)
            return
        }
        // The first click of a double click has already played or paused, so undo that.
        if clicks == 2 {
            controller.togglePlayPause()
            if let forward, seconds > 0 {
                seek(forward: forward)
            } else {
                appState.setVideoFullscreen(!appState.isVideoFullscreen)
            }
        } else if clicks == 1 {
            controller.togglePlayPause()
            onPlayPause()
        }
    }

    private func seek(forward: Bool) {
        controller.skip(by: Double(forward ? seconds : -seconds))
        let before = run?.forward == forward ? run?.total ?? 0 : 0
        run = (forward, before + seconds)
        runTask?.cancel()
        runTask = Task {
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            run = nil
        }
    }

    /// Android's two looks: "Classic" tints that side of the video under chevrons; "Pill" is just a small label.
    @ViewBuilder
    private func indicator(width: CGFloat) -> some View {
        if let run {
            let text = run.forward ? "+\(run.total)" : "-\(run.total)"
            let symbol = run.forward ? "forward.fill" : "backward.fill"
            HStack(spacing: 0) {
                if run.forward { Spacer(minLength: 0) }
                Group {
                    if style == "PILL" {
                        Label(text, systemImage: symbol)
                            .font(.callout.weight(.semibold).monospacedDigit())
                            .pill()
                            .padding(.horizontal, 48)
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: symbol).font(.title2)
                            Text(text).font(.callout.weight(.semibold).monospacedDigit())
                        }
                        .frame(width: width * sideFraction)
                        .frame(maxHeight: .infinity)
                        .background(.white.opacity(0.15), in: UnevenRoundedRectangle(
                            topLeadingRadius: run.forward ? 200 : 0, bottomLeadingRadius: run.forward ? 200 : 0,
                            bottomTrailingRadius: run.forward ? 0 : 200, topTrailingRadius: run.forward ? 0 : 200
                        ))
                    }
                }
                if !run.forward { Spacer(minLength: 0) }
            }
            .foregroundStyle(.white)
            .allowsHitTesting(false)
        }
    }
}
