import AppKit
import SwiftUI

/// Android's PlayerErrorPanel, under the player: what to try when a video won't play.
/// Android's "Copy logs" isn't here, since the Mac keeps no player log.
struct PlayerErrorPanel: View {
    let videoId: String
    let title: String

    @Environment(PlayerController.self) private var controller

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: "exclamationmark.triangle")
                .font(.headline)
            if let hint = controller.errorHint, !hint.isEmpty {
                Text(hint).foregroundStyle(.secondary).selectableText()
            }
            HStack(spacing: 8) {
                if controller.errorOffersSessionReset {
                    Button("Reset YouTube Session", systemImage: "arrow.counterclockwise") {
                        Task { await controller.retry(resettingSession: true) }
                    }
                    .buttonStyle(.borderedProminent)
                    retry.buttonStyle(.bordered)
                } else {
                    retry.buttonStyle(.borderedProminent)
                }
                Button("Open in YouTube", systemImage: "safari") {
                    if let url = URL(string: "https://www.youtube.com/watch?v=\(videoId)") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }

    private var retry: some View {
        Button("Retry", systemImage: "arrow.clockwise") { Task { await controller.retry() } }
    }
}
