import SwiftUI
import FlowCore

extension SettingsPage {
    static let hiddenContent = SettingsPage(
        id: "hidden_content", title: "Hidden from you", symbol: "nosign", parent: "taste",
        settings: [HiddenContentSettings.topics, HiddenContentSettings.blocked, HiddenContentSettings.hiddenShorts,
                   HiddenContentSettings.allowedAI]
    ) { HiddenContentSettings() }
}

/// Blocked topics and channels, and channels whose Shorts you asked not to see.
struct HiddenContentSettings: View {
    static let topics = SettingInfo("Blocked topics", keywords: ["unblock"])
    static let blocked = SettingInfo("Blocked channels", keywords: ["unblock"])
    static let hiddenShorts = SettingInfo("Shorts hidden from")

    static let allowedAI = SettingInfo("Allowed AI channels", keywords: ["AiSList", "Hide again"])

    @Environment(LibraryModel.self) private var library
    @AppStorage("aiListAllowed") private var aiAllowed = ""

    @State private var blockedTopics: [String] = []

    var body: some View {
        Form {
            if !blockedTopics.isEmpty {
                Section(Self.topics.title) {
                    ForEach(blockedTopics, id: \.self) { topic in
                        LabeledContent(topic) {
                            Button("Unblock") { unblock(topic) }
                                .hoverHelp("Unblock \(topic)")
                        }
                    }
                }
                .id(Self.topics.title)
            }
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
                                .hoverHelp("Hide \(channel.name) again")
                        }
                    }
                }
                .id(Self.allowedAI.title)
            }
        }
        .task { await reload() }
    }

    private func reload() async {
        blockedTopics = (try? await SharedRecommendations.topicPreferences().blocked) ?? []
    }

    private func unblock(_ topic: String) {
        Task {
            try? await SharedRecommendations.setTopicBlocked(topic, blocked: false)
            await reload()
        }
    }
}
