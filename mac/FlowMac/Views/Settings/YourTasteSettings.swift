import SwiftUI
import FlowCore

extension SettingsPage {
    static let yourTaste = SettingsPage(
        id: "taste", title: "Your taste", symbol: "brain.head.profile",
        settings: [YourTasteSettings.hidden, YourTasteSettings.learned, YourTasteSettings.reset]
    ) { YourTasteSettings() }
}

/// Android's "Your taste": what FlowNeuro has learned, and what you've hidden from it.
struct YourTasteSettings: View {
    static let hidden = SettingInfo("Hidden from you", "Blocked channels and hidden Shorts", keywords: ["blocked", "unblock"])
    static let learned = SettingInfo("Videos learned from", keywords: ["recommendations", "interests", "FlowNeuro"])
    static let reset = SettingInfo("Reset Recommendations", "Home starts learning from scratch")

    @Environment(LibraryModel.self) private var library
    @State private var confirmingReset = false

    var body: some View {
        Form {
            Section {
                LabeledContent(Self.learned.title, value: library.totalInteractions.formatted())
                    .id(Self.learned.title)
                LabeledContent("Top interests", value: library.topInterests(limit: 5).joined(separator: ", "))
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
