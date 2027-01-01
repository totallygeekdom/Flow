import SwiftUI
import FlowShared

/// Android's paid promotion label: says a video includes paid promotion, in YouTube's own wording
/// when it gave one. It shows while the controls are hidden, for as long as YouTube asks, counted
/// from the first time they hide. Off by default (Settings > Appearance > Player Appearance).
struct PaidPromotionChip: View {
    let videoID: String
    let controlsVisible: Bool

    @AppStorage("paidPromotionLabel") private var enabled = false
    @State private var label: SharedPaidPromotion?
    @State private var shownFor = ""
    @State private var elapsed = false

    var body: some View {
        ZStack {
            if enabled, let label, shownFor == videoID, !elapsed, !controlsVisible {
                Text(label.text ?? "Includes paid promotion")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.6), in: .capsule)
                    .transition(.opacity)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
        .task(id: "\(videoID) \(enabled)") {
            label = nil
            elapsed = false
            shownFor = videoID
            guard enabled, !videoID.isEmpty, !LocalMedia.isLocal(videoID) else { return }
            let found = try? await FlowPaidPromotion.shared.label(videoId: videoID)
            if !Task.isCancelled { label = found }
        }
        // The countdown starts once there is a label and the controls have gone, and then runs on.
        .task(id: Countdown(videoID: videoID, started: label != nil && !controlsVisible)) {
            guard let label, !controlsVisible else { return }
            started = started ?? Date()
            let left = Double(label.durationMs) / 1000 - Date().timeIntervalSince(started ?? Date())
            try? await Task.sleep(for: .seconds(max(left, 0)))
            if !Task.isCancelled { elapsed = true }
        }
        .onChange(of: videoID) { started = nil }
    }

    /// When the controls first hid with the label ready.
    @State private var started: Date?

    private struct Countdown: Equatable {
        let videoID: String
        let started: Bool
    }
}
