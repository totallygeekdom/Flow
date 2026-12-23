import SwiftUI
import FlowCore

extension SettingsPage {
    static let yourTaste = SettingsPage(
        id: "taste", title: "Your taste", symbol: "brain.head.profile",
        settings: [
            YourTasteSettings.hidden, YourTasteSettings.learned, YourTasteSettings.reset, YourTasteSettings.deepFlow,
            YourTasteSettings.deepFlowDuration, YourTasteSettings.deepFlowHistory, YourTasteSettings.deepFlowOnSearch,
        ]
    ) { YourTasteSettings() }
}

/// Android's "Your taste": what FlowNeuro has learned, and what you've hidden from it.
struct YourTasteSettings: View {
    static let hidden = SettingInfo("Hidden from you", "Blocked channels and hidden Shorts", keywords: ["blocked", "unblock"])
    static let learned = SettingInfo("Videos learned from", keywords: ["recommendations", "interests", "FlowNeuro"])
    static let reset = SettingInfo("Reset Recommendations", "Home starts learning from scratch")

    static let deepFlow = SettingInfo("Deep Flow Mode", "Pause learning and search history", keywords: ["private", "incognito"])
    static let deepFlowDuration = SettingInfo("Auto-disable after", "Learning resumes automatically", keywords: ["Deep Flow"])
    static let deepFlowHistory = SettingInfo("Save to watch history", "Keep watch history without teaching recommendations",
                                             keywords: ["Deep Flow"])
    static let deepFlowOnSearch = SettingInfo("Show on search", "A Deep Flow switch above recent searches", keywords: ["Deep Flow"])

    @Environment(LibraryModel.self) private var library
    @AppStorage("deepFlowActive") private var deepFlowActive = false
    @AppStorage("deepFlowExpireHours") private var deepFlowHours = 4
    @AppStorage("deepFlowSaveToHistory") private var deepFlowSavesHistory = false
    @AppStorage("deepFlowOnSearch") private var deepFlowShowsOnSearch = false
    @State private var confirmingReset = false

    var body: some View {
        Form {
            Section {
                LabeledContent(Self.learned.title, value: library.totalInteractions.formatted())
                    .id(Self.learned.title)
                LabeledContent("Top interests", value: library.topInterests(limit: 5).joined(separator: ", "))
            }
            Section("Deep Flow") {
                SettingToggle(Self.deepFlow, isOn: Binding(get: { deepFlowActive }, set: { DeepFlow.setActive($0) }))
                SettingPicker(Self.deepFlowDuration, selection: $deepFlowHours) {
                    ForEach(DeepFlow.durations, id: \.self) { hours in
                        Text(hours == 0 ? "Never" : hours == 1 ? "1 hour" : "\(hours) hours").tag(hours)
                    }
                }
                SettingToggle(Self.deepFlowHistory, isOn: $deepFlowSavesHistory)
                SettingToggle(Self.deepFlowOnSearch, isOn: $deepFlowShowsOnSearch)
            }
            Section {
                SettingLink(Self.hidden, page: SettingsPage.hiddenContent.id)
            }
            Section {
                Button("Reset Recommendations…", role: .destructive) { confirmingReset = true }
                    .id(Self.reset.title)
            }
        }
        .onAppear { library.refreshSharedStats() }
        .confirmationDialog("Reset what FlowNeuro has learned?", isPresented: $confirmingReset) {
            Button("Reset", role: .destructive) { library.resetRecommendations() }
        } message: {
            Text("Your subscriptions and history stay. Home starts learning from scratch.")
        }
    }
}
