import SwiftUI

extension SettingsPage {
    static let feeds = SettingsPage(
        id: "content", title: "Feeds & content", symbol: "rectangle.grid.1x2",
        settings: [
            ContentSettings.homeFeed, ContentSettings.homeChips, ContentSettings.newVideosButton,
            ContentSettings.continueWatching, ContentSettings.shortsShelf, ContentSettings.subscriptionsOnHome,
            ContentSettings.hideWatchedHome, ContentSettings.watchedThreshold,
            ContentSettings.hideWatched, ContentSettings.hideUnplayable, ContentSettings.refreshOnLaunch,
            ContentSettings.hideWatchedShorts, ContentSettings.personalNotes, ContentSettings.videoNotes,
        ]
    ) { ContentSettings() }
}

struct ContentSettings: View {
    static let homeFeed = SettingInfo("Enable Home Feed", "Show recommendations on Home")
    static let homeChips = SettingInfo("Home chips", "Show the row of chips above the feed")
    static let newVideosButton = SettingInfo("New videos button", "Show a button when a fresher feed is ready")
    static let continueWatching = SettingInfo("Continue Watching shelf", "Show a shelf of in-progress videos on the home screen.")
    static let shortsShelf = SettingInfo("Home screen shorts shelf", "Show the horizontal shorts shelf on the home screen.")
    static let subscriptionsOnHome = SettingInfo("Subscriptions on Home", "Mix videos from channels you follow into Home")
    static let hideWatchedHome = SettingInfo("Hide Watched Videos from Home", "Hide videos you've watched from Home")
    static let watchedThreshold = SettingInfo("Mark as watched when", keywords: ["watched videos"])
    static let hideWatched = SettingInfo("Hide Watched Videos from Subscriptions", "Hide videos you've watched from Subscriptions")
    static let hideUnplayable = SettingInfo("Hide Unplayable Videos from Subscriptions",
                                            "Hide private, removed and restricted videos that fail to play")
    static let refreshOnLaunch = SettingInfo("Refresh subscriptions at startup", "Check your subscription feed when the app opens")
    static let hideWatchedShorts = SettingInfo("Hide watched Shorts", "Keep Shorts you finished out of shelves and the Shorts feed")
    static let personalNotes = SettingInfo("Personal notes", "Keep private notes on channels and videos")
    static let videoNotes = SettingInfo("Video notes", "Show a note in the video description", keywords: ["personal notes"])

    @AppStorage("homeFeedEnabled") private var homeFeedEnabled = true
    @AppStorage("homeChipsEnabled") private var homeChipsEnabled = true
    @AppStorage("homeNewVideosButtonEnabled") private var newVideosButtonEnabled = true
    @AppStorage("continueWatchingEnabled") private var continueWatchingEnabled = true
    @AppStorage("homeShortsShelfEnabled") private var homeShortsShelfEnabled = true
    @AppStorage("homeSubscriptionsEnabled") private var homeSubscriptionsEnabled = true
    @AppStorage("hideWatchedVideosFromHome") private var hideWatchedVideosFromHome = false
    @AppStorage("watchedThreshold") private var threshold = "ALMOST_FINISHED"
    @AppStorage("hideWatchedSubscriptions") private var hideWatchedSubscriptions = false
    @AppStorage("hideUnplayableSubscriptions") private var hideUnplayableSubscriptions = false
    @AppStorage("refreshSubscriptionsOnLaunch") private var refreshSubscriptionsOnLaunch = false
    @AppStorage("hideWatchedShorts") private var hideWatchedShorts = true
    @AppStorage("videoNotesEnabled") private var videoNotesEnabled = true
    @AppStorage("notesEnabled") private var notesEnabled = true

    var body: some View {
        Form {
            Section("Home") {
                SettingToggle(Self.homeFeed, isOn: $homeFeedEnabled)
                SettingToggle(Self.homeChips, isOn: $homeChipsEnabled)
                SettingToggle(Self.newVideosButton, isOn: $newVideosButtonEnabled)
                SettingToggle(Self.continueWatching, isOn: $continueWatchingEnabled)
                SettingToggle(Self.shortsShelf, isOn: $homeShortsShelfEnabled)
                SettingToggle(Self.subscriptionsOnHome, isOn: $homeSubscriptionsEnabled)
                SettingToggle(Self.hideWatchedHome, isOn: $hideWatchedVideosFromHome)
            }
            Section("Subscriptions") {
                SettingToggle(Self.hideWatched, isOn: $hideWatchedSubscriptions)
                SettingToggle(Self.hideUnplayable, isOn: $hideUnplayableSubscriptions)
                SettingToggle(Self.refreshOnLaunch, isOn: $refreshSubscriptionsOnLaunch)
            }
            Section("Shorts") {
                SettingToggle(Self.hideWatchedShorts, isOn: $hideWatchedShorts)
            }
            Section("Watched videos") {
                SettingPicker(Self.watchedThreshold, selection: $threshold) {
                    Text("90% played").tag("PERCENT_90")
                    Text("95% played").tag("PERCENT_95")
                    Text("99% played").tag("PERCENT_99")
                    Text("Almost finished (last minute)").tag("ALMOST_FINISHED")
                }
            }
            Section("Personal notes") {
                SettingToggle(Self.personalNotes, isOn: $notesEnabled)
                SettingToggle(Self.videoNotes, isOn: $videoNotesEnabled)
                    .disabled(!notesEnabled)
            }
        }
    }
}
