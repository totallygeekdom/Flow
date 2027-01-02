import AppKit
import SwiftUI

/// The GIF or picture under a comment's text, as on Android; click it for the full size.
/// In Low Data Mode, or with "GIFs on Wi-Fi only" on a hotspot, nothing loads until you ask.
struct CommentImageView: View {
    let url: URL
    /// Width over height.
    let ratio: Double

    @AppStorage("commentGifsEnabled") private var enabled = true
    @AppStorage("commentGifsWifiOnly", store: .standard) private var wifiOnly = false
    @State private var showsFullSize = false
    @State private var requested = false

    private var loads: Bool {
        requested || !(NetworkCost.shared.isConstrained || (wifiOnly && NetworkCost.shared.isExpensive))
    }

    var body: some View {
        if enabled, !loads {
            Button("Show GIF") { requested = true }
                .clickable()
        } else if enabled {
            Button { showsFullSize = true } label: {
                AnimatedImage(url: url)
                    .aspectRatio(ratio, contentMode: .fit)
                    .frame(maxWidth: 180 * ratio, maxHeight: 180)
                    .background(.quaternary)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            .hoverHelp("Show full size")
            .clickable()
            .popover(isPresented: $showsFullSize) {
                AnimatedImage(url: url)
                    .aspectRatio(ratio, contentMode: .fit)
                    .frame(width: min(480 * ratio, 640), height: min(480, 640 / ratio))
                    .padding(8)
            }
        }
    }
}

/// SwiftUI's images don't animate; AppKit's image view plays a GIF.
private struct AnimatedImage: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSImageView {
        let view = ClickThroughImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.animates = true
        // Lets SwiftUI decide the size, whatever the picture's own is.
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        context.coordinator.task = Task { @MainActor [weak view] in
            guard let (data, _) = try? await URLSession.shared.data(from: url) else { return }
            view?.image = NSImage(data: data)
        }
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {}

    static func dismantleNSView(_ view: NSImageView, coordinator: Coordinator) {
        coordinator.task?.cancel()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var task: Task<Void, Never>?
    }
}

/// Leaves clicks to the SwiftUI button around it.
private final class ClickThroughImageView: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
