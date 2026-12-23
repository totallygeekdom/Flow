import SwiftUI
import FlowCore

extension SettingsPage {
    static let hiddenContent = SettingsPage(
        id: "hidden_content", title: "Hidden from you", symbol: "nosign", parent: "taste",
        settings: [HiddenContentSettings.blocked, HiddenContentSettings.hiddenShorts]
    ) { HiddenContentSettings() }
}

/// Blocked channels, and channels whose Shorts you asked not to see.
struct HiddenContentSettings: View {
    static let blocked = SettingInfo("Blocked channels", keywords: ["unblock"])
    static let hiddenShorts = SettingInfo("Shorts hidden from")

    @Environment(LibraryModel.self) private var library

    var body: some View {
        Form {
            Section(Self.blocked.title) {
                if library.data.blockedChannels.isEmpty {
                    Text("No blocked channels. Right-click a video and choose Block Channel.")
                        .foregroundStyle(.secondary)
                }
                ForEach(library.data.blockedChannels) { channel in
                    LabeledContent(channel.name) {
                        Button("Unblock") { library.unblockChannel(channel.id) }
                    }
                }
            }
            .id(Self.blocked.title)
            if !library.data.shortsHiddenChannels.isEmpty {
                Section(Self.hiddenShorts.title) {
                    ForEach(library.data.shortsHiddenChannels) { channel in
                        LabeledContent(channel.name) {
                            Button("Show") { library.setShortsHidden(false, for: channel) }
                        }
                    }
                }
                .id(Self.hiddenShorts.title)
            }
        }
    }
}
