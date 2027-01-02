import SwiftUI
import FlowCore

extension SettingsPage {
    static let subscriptions = SettingsPage(
        id: "subscriptions", title: "Subscriptions", symbol: "play.square.stack",
        settings: [SubscriptionsSettings.showVideos, SubscriptionsSettings.showShorts, SubscriptionsSettings.shortsShelf, SubscriptionsSettings.showLive, SubscriptionsSettings.showUpcoming, SubscriptionsSettings.collaborations, SubscriptionsSettings.postsChip, SubscriptionsSettings.groups, SubscriptionsSettings.allChip, SubscriptionsSettings.ungrouped, SubscriptionsSettings.groupBadges, SubscriptionsSettings.countImported, SubscriptionsSettings.channelNotes, SubscriptionsSettings.refreshWhenOpened, SubscriptionsSettings.checkedCount, SubscriptionsSettings.searchAll]
    ) { SubscriptionsSettings() }
}

/// Android's Subscriptions switches, with its starting values. The ones about watched and
/// unplayable videos are on Feeds & content.
struct SubscriptionsSettings: View {
    static let showVideos = SettingInfo("Subscription videos", "Show regular videos in the subscription feed")
    static let showShorts = SettingInfo("Subscription shorts", "Show Shorts in the subscription feed")
    static let shortsShelf = SettingInfo("Subscriptions shorts shelf", "Show a Shorts shelf in the subscription feed")
    static let showLive = SettingInfo("Subscription live streams", "Show live and recent streams in the feed")
    static let showUpcoming = SettingInfo("Upcoming videos", "Show premieres and scheduled streams")
    static let collaborations = SettingInfo("Collaborations", "Videos made with channels you follow")
    static let postsChip = SettingInfo("Posts chip", "Show the Posts chip above the feed")
    static let groups = SettingInfo("Channel groups", "Off hides groups from Subscriptions and shows every channel")
    static let allChip = SettingInfo("All chip", "Off opens the feed on your first group")
    static let ungrouped = SettingInfo("Ungrouped group", "A chip for channels in no group")
    static let groupBadges = SettingInfo("Show group on channel avatars", "Label avatars with their subscription group")
    static let countImported = SettingInfo("Count imported history as watched", "Videos from a YouTube history import show as watched")
    static let channelNotes = SettingInfo("Channel notes", "Show a note on the channel page")
    static let refreshWhenOpened = SettingInfo("Refresh when opened", "Off: only the Refresh button refreshes")
    static let checkedCount = SettingInfo("Checked video count", "Show how many videos were checked on refresh")
    static let searchAll = SettingInfo("Search all of YouTube", "The search button opens app search")

    @AppStorage("subsShowVideos") private var showVideos = true
    @AppStorage("subsShowShorts") private var showShorts = true
    @AppStorage("subsShortsShelf") private var shortsShelf = true
    @AppStorage("subsShowLive") private var showLive = true
    @AppStorage("subsShowUpcoming") private var showUpcoming = true
    @AppStorage("subsCollaborations") private var collaborations = true
    @AppStorage("subsPostsChip") private var postsChip = true
    @AppStorage("subsGroupsEnabled") private var groups = true
    @AppStorage("subsAllChip") private var allChip = true
    @AppStorage("subsUngrouped") private var ungrouped = false
    @AppStorage("showChannelGroupBadges") private var groupBadges = false
    @AppStorage("countImportedAsWatched") private var countImported = false
    @AppStorage("channelNotesEnabled") private var channelNotes = true
    @AppStorage("subsRefreshWhenOpened") private var refreshWhenOpened = true
    @AppStorage("subsShowCheckedVideoCount") private var checkedCount = true
    @AppStorage("subsSearchOpensGlobal") private var searchAll = false
    @Environment(LibraryModel.self) private var library

    /// Turning "All" off needs a group to open the feed on instead.
    private var hasGroup: Bool {
        library.subscriptions.state.groups.contains { !$0.isUngrouped }
    }

    var body: some View {
        Form {
            Section("Feed") {
                SettingToggle(Self.showVideos, isOn: $showVideos)
                SettingToggle(Self.showShorts, isOn: $showShorts)
                SettingToggle(Self.shortsShelf, isOn: $shortsShelf)
                SettingToggle(Self.showLive, isOn: $showLive)
                SettingToggle(Self.showUpcoming, isOn: $showUpcoming)
                SettingToggle(Self.collaborations, isOn: $collaborations)
                SettingToggle(Self.countImported, isOn: $countImported)
            }
            Section("Chips") {
                SettingToggle(Self.postsChip, isOn: $postsChip)
                SettingToggle(Self.groups, isOn: $groups)
                SettingToggle(Self.allChip, isOn: Binding(get: { allChip || !hasGroup }, set: { allChip = $0 }))
                    .disabled(!hasGroup)
                SettingToggle(Self.ungrouped, isOn: $ungrouped)
                SettingToggle(Self.groupBadges, isOn: $groupBadges)
            }
            Section("Notes") {
                SettingToggle(Self.channelNotes, isOn: $channelNotes)
            }
            Section("Refresh and search") {
                SettingToggle(Self.refreshWhenOpened, isOn: $refreshWhenOpened)
                SettingToggle(Self.checkedCount, isOn: $checkedCount)
                SettingToggle(Self.searchAll, isOn: $searchAll)
            }
            if !library.data.shortsHiddenChannels.isEmpty {
                Section("Shorts hidden from") {
                    ForEach(library.data.shortsHiddenChannels) { channel in
                        LabeledContent(channel.name) {
                            Button("Show") { library.setShortsHidden(false, for: channel) }
                        }
                    }
                }
            }
        }
    }
}
