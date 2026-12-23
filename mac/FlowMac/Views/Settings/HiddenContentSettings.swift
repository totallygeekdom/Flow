import SwiftUI
import FlowCore

extension SettingsPage {
    static let hiddenContent = SettingsPage(
        id: "hidden_content", title: "Hidden from you", symbol: "nosign", parent: "taste",
        settings: [HiddenContentSettings.blocked, HiddenContentSettings.hiddenShorts,
                   HiddenContentSettings.allowedAI]
    ) { HiddenContentSettings() }
}

/// Blocked channels, and channels whose Shorts you asked not to see.
struct HiddenContentSettings: View {
    static let blocked = SettingInfo("Blocked channels", keywords: ["unblock"])
    static let hiddenShorts = SettingInfo("Shorts hidden from")

    static let allowedAI = SettingInfo("Allowed AI channels", keywords: ["AiSList", "Hide again"])

    @Environment(LibraryModel.self) private var library
    @AppStorage("aiListAllowed") private var aiAllowed = ""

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
            let allowed = SharedAiList.allowedChannels(aiAllowed)
            if !allowed.isEmpty {
                Section(Self.allowedAI.title) {
                    ForEach(allowed) { channel in
                        LabeledContent(channel.name) {
                            Button("Hide Again") { library.aiList.disallow(channel.id) }
                                .help("Hide \(channel.name) again")
                        }
                    }
                }
                .id(Self.allowedAI.title)
            }
        }
    }
}
