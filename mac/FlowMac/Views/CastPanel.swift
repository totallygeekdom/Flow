import AVFoundation
import SwiftUI
import FlowCore

/// Android's cast dialog (the DLNA TVs found on the network, or the one playing with Stop
/// Casting), with AirPlay in the same menu.
struct CastPanel: View {
    /// In the settings pop-up the heading and width come from the panel.
    var inSidePanel = false
    /// The DLNA part. The player's button leaves it out when "Cast Button" is off.
    var showsTVs = true
    /// Closes the pop-up.
    var onClose: () -> Void
    @Environment(PlayerController.self) private var controller
    @Environment(\.isPlayerScreen) private var isPlayerScreen
    @AppStorage("airPlayButtonEnabled") private var showsAirPlay = true
    @State private var airPlay = AirPlayOpener()
    private let cast = CastModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !inSidePanel {
                HStack(spacing: 8) {
                    Text(title).font(.headline)
                    if showsTVs, cast.isDiscovering { ProgressView().controlSize(.small) }
                }
            } else if cast.isDiscovering {
                ProgressView().controlSize(.small)
            }
            if showsTVs { tvs }
            if showsTVs, showsAirPlay { Divider() }
            if showsAirPlay { airPlayRow }
        }
        .padding()
        .frame(width: inSidePanel ? nil : 320, alignment: .leading)
        .frame(maxWidth: inSidePanel ? .infinity : nil, alignment: .leading)
        .onAppear { if showsTVs, !cast.isCasting { cast.startDiscovery() } }
        .onDisappear { cast.stopDiscovery() }
    }

    private var title: String {
        if !showsTVs { return "AirPlay" }
        return cast.isCasting ? "Casting" : "Cast to Device"
    }

    @ViewBuilder
    private var tvs: some View {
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

    /// The list of AirPlay devices is macOS's own, so this row opens it.
    private var airPlayRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                AirPlayButton(player: controller.player, opener: airPlay, dark: isPlayerScreen)
                    .frame(width: 18, height: 18)
                    .tooltip("AirPlay")
                Button { airPlay.open() } label: {
                    Text("AirPlay…")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .clickable()
            }
            // Most videos are picture and sound joined here, which AirPlay can't send as picture.
            if controller.player.currentItem?.asset is AVComposition {
                Text("AirPlay sends only this video's sound. For the picture, use Screen Mirroring.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
