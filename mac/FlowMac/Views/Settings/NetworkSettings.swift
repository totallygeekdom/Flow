import SwiftUI

extension SettingsPage {
    static let network = SettingsPage(
        id: "network", title: "Network", symbol: "network",
        settings: [NetworkSettings.streamClient]
    ) { NetworkSettings() }
}

/// Android's "Network" page. Its proxy isn't here: the video player only follows the Mac's own
/// proxy, set in System Settings, so one set inside Flow would leave video connecting directly.
struct NetworkSettings: View {
    static let streamClient = SettingInfo("Stream client", "Flow asks this client for videos first",
                                          keywords: ["player client", "visionos", "android vr", "buffering"])

    @AppStorage("stream_client", store: .standard) private var client = "automatic"

    var body: some View {
        Form {
            Section {
                SettingPicker(Self.streamClient, selection: $client) {
                    Text("Automatic").tag("automatic")
                    Text("visionOS").tag("visionos")
                    Text("visionOS Experimental").tag("visionos_experimental")
                    Text("TV Simply").tag("tv_simply")
                    Text("Android VR (often stops a minute in)").tag("android_vr")
                }
            } header: {
                Text("Video streams")
            } footer: {
                Text("If this client fails, Flow tries the others in its usual order.")
            }
            Section {
                Text("To use a proxy, set one for your network in System Settings. Flow and its video player both follow it.")
                    .foregroundStyle(.secondary)
                Link("Open Network settings", destination: URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension")!)
            }
        }
    }
}
