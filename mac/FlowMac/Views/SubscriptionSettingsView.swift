import SwiftUI
import FlowCore

/// Settings > Subscriptions: Android's switches, with its starting values.
struct SubscriptionSettingsView: View {
    @AppStorage("subsShowVideos") private var showVideos = true
    @AppStorage("subsShowShorts") private var showShorts = true
    @AppStorage("subsShortsShelf") private var shortsShelf = true
    @AppStorage("subsShowLive") private var showLive = true
    @AppStorage("subsShowUpcoming") private var showUpcoming = true
    @AppStorage("subsCollaborations") private var collaborations = true
    @AppStorage("subsPostsChip") private var postsChip = true
    @AppStorage("subsAllChip") private var allChip = true
    @AppStorage("subsUngrouped") private var ungrouped = false
    @AppStorage("showChannelGroupBadges") private var groupBadges = false
    @AppStorage("hideWatchedSubscriptions") private var hideWatched = false
    @AppStorage("hideUnplayableSubscriptions") private var hideUnplayable = false
    @AppStorage("refreshSubscriptionsOnLaunch") private var refreshOnLaunch = false
    @AppStorage("subsRefreshWhenOpened") private var refreshWhenOpened = true
    @AppStorage("subsShowCheckedVideoCount") private var checkedCount = true
    @AppStorage("subsSearchOpensGlobal") private var searchAll = false
    @AppStorage("watchedThreshold") private var watchedThreshold = "ALMOST_FINISHED"
    @AppStorage("countImportedAsWatched") private var countImported = false
    @AppStorage("channelNotesEnabled") private var channelNotes = true
    @Environment(LibraryModel.self) private var library

    /// Turning "All" off needs a group to open the feed on instead.
    private var hasGroup: Bool {
        library.subscriptions.state.groups.contains { !$0.isUngrouped }
    }

    var body: some View {
        Form {
            Section("Feed") {
                toggle("Subscription videos", "Show regular videos in the subscription feed", $showVideos)
                toggle("Subscription shorts", "Show Shorts in the subscription feed", $showShorts)
                toggle("Subscriptions shorts shelf", "Show a Shorts shelf in the subscription feed", $shortsShelf)
                toggle("Subscription live streams", "Show live and recent streams in the feed", $showLive)
                toggle("Upcoming videos", "Show premieres and scheduled streams", $showUpcoming)
                toggle("Collaborations", "Videos made with channels you follow", $collaborations)
            }
            Section("Chips") {
                toggle("Posts chip", "Show the Posts chip above the feed", $postsChip)
                toggle("All chip", "Off opens the feed on your first group",
                       Binding(get: { allChip || !hasGroup }, set: { allChip = $0 }))
                    .disabled(!hasGroup)
                toggle("Ungrouped group", "A chip for channels in no group", $ungrouped)
                toggle("Show group on channel avatars", "Label avatars with their subscription group", $groupBadges)
            }
            Section("Watched and unplayable") {
                toggle("Hide Watched Videos from Subscriptions", "Hide videos you've watched from Subscriptions", $hideWatched)
                Picker("Mark as watched when", selection: $watchedThreshold) {
                    Text("90% played").tag("PERCENT_90")
                    Text("95% played").tag("PERCENT_95")
                    Text("99% played").tag("PERCENT_99")
                    Text("Almost finished (last minute)").tag("ALMOST_FINISHED")
                }
                toggle("Count imported history as watched", "Videos from a YouTube history import show as watched", $countImported)
                toggle("Hide Unplayable Videos from Subscriptions", "Hide private, removed and restricted videos that fail to play", $hideUnplayable)
            }
            Section("Notes") {
                toggle("Channel notes", "Show a note on the channel page", $channelNotes)
            }
            Section("Refresh and search") {
                toggle("Refresh subscriptions at startup", "Check your subscription feed when the app opens", $refreshOnLaunch)
                toggle("Refresh when opened", "Off: only the Refresh button refreshes", $refreshWhenOpened)
                toggle("Checked video count", "Show how many videos were checked on refresh", $checkedCount)
                toggle("Search all of YouTube", "The search button opens app search", $searchAll)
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

    private func toggle(_ title: String, _ subtitle: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
            Text(subtitle)
        }
    }
}
