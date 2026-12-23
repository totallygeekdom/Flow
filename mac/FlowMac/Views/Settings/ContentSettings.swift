import SwiftUI

extension SettingsPage {
    static let feeds = SettingsPage(
        id: "content", title: "Feeds & content", symbol: "rectangle.grid.1x2",
        settings: [
            ContentSettings.hideWatched, ContentSettings.hideUnplayable, ContentSettings.refreshOnLaunch,
            ContentSettings.hideWatchedShorts, ContentSettings.videoNotes,
        ]
    ) { ContentSettings() }
}

struct ContentSettings: View {
    static let hideWatched = SettingInfo("Hide Watched Videos from Subscriptions", "Hide videos you've watched from Subscriptions")
    static let hideUnplayable = SettingInfo("Hide Unplayable Videos from Subscriptions",
                                            "Hide private, removed and restricted videos that fail to play")
    static let refreshOnLaunch = SettingInfo("Refresh subscriptions at startup", "Check your subscription feed when the app opens")
    static let hideWatchedShorts = SettingInfo("Hide watched Shorts", "Keep Shorts you finished out of shelves and the Shorts feed")
    static let videoNotes = SettingInfo("Video notes", "Show a note in the video description", keywords: ["personal notes"])

    @AppStorage("hideWatchedSubscriptions") private var hideWatchedSubscriptions = false
    @AppStorage("hideUnplayableSubscriptions") private var hideUnplayableSubscriptions = false
    @AppStorage("refreshSubscriptionsOnLaunch") private var refreshSubscriptionsOnLaunch = false
    @AppStorage("hideWatchedShorts") private var hideWatchedShorts = true
    @AppStorage("videoNotesEnabled") private var videoNotesEnabled = true

    var body: some View {
        Form {
            Section("Subscriptions") {
                SettingToggle(Self.hideWatched, isOn: $hideWatchedSubscriptions)
                SettingToggle(Self.hideUnplayable, isOn: $hideUnplayableSubscriptions)
                SettingToggle(Self.refreshOnLaunch, isOn: $refreshSubscriptionsOnLaunch)
            }
            Section("Shorts") {
                SettingToggle(Self.hideWatchedShorts, isOn: $hideWatchedShorts)
            }
            Section("Personal notes") {
                SettingToggle(Self.videoNotes, isOn: $videoNotesEnabled)
            }
        }
    }
}
