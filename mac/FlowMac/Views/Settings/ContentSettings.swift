import SwiftUI

extension SettingsPage {
    static let feeds = SettingsPage(
        id: "content", title: "Feeds & content", symbol: "rectangle.grid.1x2",
        settings: [
            ContentSettings.region, ContentSettings.refreshOnReselect, ContentSettings.feedAutoplay,
            ContentSettings.homeFeed, ContentSettings.homeChips, ContentSettings.newVideosButton,
            ContentSettings.continueWatching, ContentSettings.shortsShelf, ContentSettings.subscriptionsOnHome,
            ContentSettings.hideWatchedHome, ContentSettings.watchedThreshold,
            ContentSettings.hideWatched, ContentSettings.hideWatchedSuggestions, ContentSettings.hideUnplayable, ContentSettings.refreshOnLaunch,
            ContentSettings.hideWatchedShorts, ContentSettings.personalNotes, ContentSettings.videoNotes,
            ContentSettings.hideMembersOnly, ContentSettings.channelVideosTab, ContentSettings.showShorts,
            ContentSettings.channelShortsTab, ContentSettings.searchShorts, ContentSettings.shareWithoutText,
            ContentSettings.sharedLinks,
            ContentSettings.exploreStart, ContentSettings.removeWatched,
        ] + LibrarySection.allCases.map(ContentSettings.shows)
    ) { ContentSettings() }
}

struct ContentSettings: View {
    static let removeWatched = SettingInfo("Remove watched videos from Watch Later",
                                           "Take videos out of Watch later once you finish them")

    static func shows(_ section: LibrarySection) -> SettingInfo {
        SettingInfo("Show \(section.title) in Library", keywords: ["library sections", "hide"])
    }

    static let region = SettingInfo("Content region", keywords: ["country", "trending"])
    static let refreshOnReselect = SettingInfo("Refresh Home when you choose it again")
    static let feedAutoplay = SettingInfo("Autoplay on Home", "Plays the video you stop on, muted, right in the feed",
                                          keywords: ["preview"])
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
    static let hideWatchedSuggestions = SettingInfo("Hide watched videos from suggestions",
                                                    "Keep them out of Up next and autoplay")
    static let hideMembersOnly = SettingInfo("Hide members-only videos", "In search, channels, Home and suggestions")
    static let channelVideosTab = SettingInfo("Open channels on Videos", "Start on Videos instead of Home")
    static let showShorts = SettingInfo("Show Shorts", "Hide Shorts everywhere. Saved Shorts and history are kept.")
    static let channelShortsTab = SettingInfo("Shorts tab on channels", "Keep a channel's Shorts tab while Shorts are hidden")
    static let searchShorts = SettingInfo("Shorts in search", "Keep the Shorts chip in search while Shorts are hidden")
    static let sharedLinks = SettingInfo("Shared links", "A video sent to Flow by a service, drop or the clipboard",
                                         keywords: ["open link", "queue"])
    static let shareWithoutText = SettingInfo("Share links without text",
                                              "Share just the video link, without the “Check out this video” message")
    static let exploreStart = SettingInfo("Open Explore on", "The category Explore shows first")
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
    @AppStorage("hideMembersOnly") private var hideMembersOnly = false
    @AppStorage("channelOpensOnVideos") private var channelOpensOnVideos = false
    @AppStorage("shortsContentEnabled") private var showsShorts = true
    @AppStorage("channelShortsTabWhenHidden") private var channelShortsTab = false
    @AppStorage("searchShortsWhenHidden") private var searchShorts = false
    @AppStorage("shareWithoutText") private var shareWithoutText = false
    @AppStorage("sharedLinkAction") private var sharedLinkAction = "ASK_WHILE_PLAYING"
    @AppStorage("exploreStartCategory") private var exploreStart = "LAST"
    @AppStorage("hideWatchedSuggestions") private var hideWatchedSuggestions = false
    @AppStorage("videoNotesEnabled") private var videoNotesEnabled = true
    @AppStorage("notesEnabled") private var notesEnabled = true
    @AppStorage("removeWatchedFromWatchLater") private var removeWatched = false
    @AppStorage("hiddenLibrarySections") private var hiddenSections = ""

    @AppStorage("trendingRegion", store: .standard) private var region = "US"
    @AppStorage("refreshHomeOnReselect") private var refreshOnReselect = true
    @AppStorage("feedAutoplay") private var feedAutoplay = "OFF"
    @Environment(LibraryModel.self) private var library

    private var regions: [(code: String, name: String)] {
        SharedHome.regionCodes
            .map { (code: $0, name: Locale.current.localizedString(forRegionCode: $0) ?? $0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        Form {
            Section("Everywhere") {
                SettingToggle(Self.hideMembersOnly, isOn: $hideMembersOnly)
                    .onChange(of: hideMembersOnly) { library.updateHome() }
            }
            Section("Home") {
                SettingPicker(Self.region, selection: $region) {
                    ForEach(regions, id: \.code) { Text($0.name).tag($0.code) }
                }
                .onChange(of: region) { library.updateHome() }
                SettingToggle(Self.refreshOnReselect, isOn: $refreshOnReselect)
                SettingPicker(Self.feedAutoplay, selection: $feedAutoplay) {
                    Text("Off").tag("OFF")
                    Text("Wi-Fi only").tag("WIFI_ONLY")
                    Text("Always").tag("ALWAYS")
                }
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
            Section("Channels") {
                SettingToggle(Self.channelVideosTab, isOn: $channelOpensOnVideos)
            }
            Section("Shorts") {
                SettingToggle(Self.showShorts, isOn: $showsShorts)
                    .onChange(of: showsShorts) { library.updateHome() }
                // As on Android, these show as on while Shorts themselves are.
                SettingToggle(Self.channelShortsTab, isOn: Binding(
                    get: { channelShortsTab || showsShorts }, set: { channelShortsTab = $0 }))
                    .disabled(showsShorts)
                SettingToggle(Self.searchShorts, isOn: Binding(
                    get: { searchShorts || showsShorts }, set: { searchShorts = $0 }))
                    .disabled(showsShorts)
                SettingToggle(Self.hideWatchedShorts, isOn: $hideWatchedShorts)
            }
            Section("Library") {
                ForEach(LibrarySection.allCases) { section in
                    SettingToggle(Self.shows(section), isOn: Binding(
                        get: { !LibrarySection.hidden(hiddenSections).contains(section) },
                        set: { shown in
                            var hidden = LibrarySection.hidden(hiddenSections)
                            if shown { hidden.remove(section) } else { hidden.insert(section) }
                            hiddenSections = hidden.map(\.rawValue).sorted().joined(separator: ",")
                        }))
                        // Saved Shorts and Notes follow their own switches first.
                        .disabled(section == .savedShorts && !showsShorts || section == .notes && !notesEnabled)
                }
            }
            Section("Watched videos") {
                SettingToggle(Self.removeWatched, isOn: $removeWatched)
                SettingToggle(Self.hideWatchedSuggestions, isOn: $hideWatchedSuggestions)
                SettingPicker(Self.watchedThreshold, selection: $threshold) {
                    Text("70% played").tag("PERCENT_70")
                    Text("75% played").tag("PERCENT_75")
                    Text("80% played").tag("PERCENT_80")
                    Text("85% played").tag("PERCENT_85")
                    Text("90% played").tag("PERCENT_90")
                    Text("95% played").tag("PERCENT_95")
                    Text("99% played").tag("PERCENT_99")
                    Text("Almost finished (last minute)").tag("ALMOST_FINISHED")
                }
            }
            Section("Sharing") {
                SettingToggle(Self.shareWithoutText, isOn: $shareWithoutText)
                SettingPicker(Self.sharedLinks, selection: $sharedLinkAction) {
                    Text("Play it").tag("PLAY")
                    Text("Ask while something plays").tag("ASK_WHILE_PLAYING")
                    Text("Always ask").tag("ALWAYS_ASK")
                }
            }
            Section("Explore") {
                SettingPicker(Self.exploreStart, selection: $exploreStart) {
                    Text("Last category").tag("LAST")
                    ForEach(ExploreCategory.allCases) { Text($0.title).tag($0.rawValue.uppercased()) }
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
