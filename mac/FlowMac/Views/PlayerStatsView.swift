import SwiftUI
import AVFoundation

/// Android's "Stats for nerds": what's playing and how well it's arriving, over the video.
struct PlayerStatsView: View {
    @Environment(PlayerController.self) private var controller

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let lines = self.lines
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Stats for Nerds").fontWeight(.semibold)
                    Spacer()
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
                    }
                    .hoverHelp("Copy these numbers")
                    IconButton("Close", systemImage: "xmark") { controller.showsStats = false }
                }
                .buttonStyle(.plain)
                ForEach(lines, id: \.self) { Text($0) }
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.white)
            .padding(10)
            .frame(width: 260)
            .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
            .clickable()
        }
        .padding(.top, 56)
        .padding(.leading, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var lines: [String] {
        let item = controller.player.currentItem
        let size = item?.presentationSize ?? .zero
        let log = item?.accessLog()?.events.last
        let bandwidth = log?.observedBitrate ?? 0
        let ahead = max(controller.bufferedTime - controller.currentTime, 0)
        return [
            "Video ID: \(controller.info?.video.id ?? "-")",
            "Video: \(Int(size.width))×\(Int(size.height))",
            "Bandwidth: " + (bandwidth > 0 ? String(format: "%.1f Mbit/s", bandwidth / 1_000_000) : "-"),
            "Buffered: " + String(format: "%.1f s", ahead),
            "Dropped frames: \(max(log?.numberOfDroppedVideoFrames ?? 0, 0))",
            "Volume: \(Int(controller.volume * 100))%",
            "Speed: \(controller.rate.formatted())×",
        ]
    }
}
