import SwiftUI
import FlowCore

/// Android's cast dialog: the TVs found on the network, or the one playing with Stop Casting.
struct CastPanel: View {
    /// In the settings pop-up the heading and width come from the panel.
    var inSidePanel = false
    /// Closes the pop-up.
    var onClose: () -> Void
    @Environment(PlayerController.self) private var controller
    private let cast = CastModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !inSidePanel {
                HStack(spacing: 8) {
                    Text(cast.isCasting ? "Casting" : "Cast to Device").font(.headline)
                    if cast.isDiscovering { ProgressView().controlSize(.small) }
                }
            } else if cast.isDiscovering {
                ProgressView().controlSize(.small)
            }
            if cast.isCasting {
                Text("Now casting: \(controller.info?.video.title ?? "")")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Stop Casting") {
                    cast.disconnect()
                    onClose()
                }
                .buttonStyle(.glassProminent)
            } else if cast.devices.isEmpty {
                Group {
                    Text(cast.isDiscovering ? "Searching for DLNA devices..."
                         : "No DLNA/UPnP renderers found on this network.\n\nMake sure your TV or media player (VLC, Kodi, etc.) is on the same Wi-Fi network and has media renderer mode enabled.")
                    Text("Chromecast and other Google Cast devices aren't supported.")
                    // macOS asks once before an app may look around the network.
                    if !cast.isDiscovering {
                        Text("macOS must also allow it: System Settings > Privacy & Security > Local Network.")
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(cast.devices) { device in
                            Button {
                                if let video = controller.info?.video {
                                    cast.cast(to: device, video: video, controller: controller)
                                }
                                onClose()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "play.fill").foregroundStyle(.tint)
                                    Text(device.name)
                                    Spacer()
                                }
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .clickable()
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: 240)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding()
        .frame(width: inSidePanel ? nil : 320, alignment: .leading)
        .frame(maxWidth: inSidePanel ? .infinity : nil, alignment: .leading)
        .onAppear { if !cast.isCasting { cast.startDiscovery() } }
        .onDisappear { cast.stopDiscovery() }
    }
}
