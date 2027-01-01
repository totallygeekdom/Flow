import AppKit
import SwiftUI

/// Android's PlayerErrorPanel, under the player: what to try when a video won't play.
/// The Mac keeps no player log, so "Copy Logs" copies what's known about this failure.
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
                    .buttonStyle(.glassProminent)
                    retry.buttonStyle(.glass)
                } else {
                    retry.buttonStyle(.glassProminent)
                }
                Button("Copy Logs", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(report, forType: .string)
                }
                .buttonStyle(.glass)
                .hoverHelp("Copy the details of this failure")
                Button("Open in YouTube", systemImage: "safari") {
                    if let url = URL(string: "https://www.youtube.com/watch?v=\(videoId)") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.glass)
            }
            .controlSize(.large)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.red.opacity(0.12), in: .rect(cornerRadius: Design.panelRadius, style: .continuous))
    }

    private var report: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        return """
        Flow Mac \(version), macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
        \(Date().formatted(.iso8601))
        Video: \(videoId)
        \(title)
        \(controller.errorHint ?? "")
        \(controller.errorMessage ?? "")
        """
    }

    private var retry: some View {
        Button("Retry", systemImage: "arrow.clockwise") { Task { await controller.retry() } }
    }
}
