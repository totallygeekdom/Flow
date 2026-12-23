import SwiftUI
import FlowCore

/// The Settings window (Flow > Settings…, or ⌘,).
///
/// `@AppStorage` saves a value in UserDefaults automatically, so it survives
/// relaunches with no extra code.
struct SettingsView: View {
    // Every default below matches Android Flow's.
    @AppStorage("dearrowEnabled") private var dearrowEnabled = false
    @AppStorage("dearrowThumbnailsOnly") private var dearrowThumbnailsOnly = false
    @AppStorage("skipSeconds") private var skipSeconds = 10
    @AppStorage("returnYouTubeDislike") private var returnYouTubeDislike = true
    @AppStorage("miniPlayerScale") private var miniPlayerScale = 0.45
    @AppStorage("miniPlayerShowSkipControls") private var miniPlayerShowSkipControls = false
    @AppStorage("frameStepButtons") private var frameStepButtons = false
    @AppStorage("queueAutoplayEnabled") private var queueAutoplayEnabled = true
    @AppStorage("videoAmbientModeEnabled") private var ambientMode = false
    @AppStorage("videoAmbientGlowEnabled") private var ambientGlow = false
    @AppStorage("videoAmbientResponsive") private var ambientResponsive = false
    @AppStorage("breakReminder") private var breakReminder = false
    @AppStorage("breakFrequency") private var breakFrequency = 30
    @AppStorage("doubleTapSeekSeconds") private var doubleTapSeekSeconds = 10
    @AppStorage("doubleTapSeekZone") private var doubleTapSeekZone = "NORMAL"
    @AppStorage("seekIndicatorStyle") private var seekIndicatorStyle = "DOME"
    @AppStorage("autoPipEnabled") private var autoPipEnabled = true
    @AppStorage("overlayNextPrevEnabled") private var overlayNextPrevEnabled = true
    @AppStorage("showRelatedVideos") private var showRelatedVideos = true
    @AppStorage("hideWatchedSubscriptions") private var hideWatchedSubscriptions = false
    @AppStorage("hideUnplayableSubscriptions") private var hideUnplayableSubscriptions = false
    @AppStorage("refreshSubscriptionsOnLaunch") private var refreshSubscriptionsOnLaunch = false
    @AppStorage("shortsPlaybackMode") private var shortsPlaybackMode = "loop"
    @AppStorage("shortsAutoScrollSeconds") private var shortsAutoScrollSeconds = 10
    @AppStorage("hideWatchedShorts") private var hideWatchedShorts = true
    @AppStorage("commentsEnabled") private var commentsEnabled = true
    @AppStorage("commentsPreviewEnabled") private var commentsPreview = true
    @AppStorage("homeFeedColumns") private var feedColumns = FeedColumns.auto.rawValue
    @Environment(PlayerController.self) private var playerController
    @Environment(LibraryModel.self) private var library
    @State private var confirmingReset = false

    var body: some View {
        TabView {
            Form {
                // Bound to the player, so the change applies to the video that's playing.
                Picker("Preferred quality", selection: Binding(
                    get: { playerController.maxHeight },
                    set: { playerController.maxHeight = $0 }
                )) {
                    ForEach(PlayerController.qualityOptions, id: \.self) { Text(verbatim: "\($0)p").tag($0) }
                }
                Toggle(isOn: Binding(
                    get: { playerController.autoplay },
                    set: { playerController.autoplay = $0 }
                )) {
                    Text("Autoplay related videos")
                    Text("Play a suggested video when nothing is queued")
                }
                .disabled(playerController.isLooping)
                Toggle(isOn: $queueAutoplayEnabled) {
                    Text("Autoplay queued videos")
                    Text("Play the next video in a playlist or Watch Later")
                }
                .disabled(playerController.isLooping)
                // As on Android, looping switches related autoplay off.
                Toggle(isOn: Binding(
                    get: { playerController.isLooping },
                    set: { playerController.isLooping = $0; if $0 { playerController.autoplay = false } }
                )) {
                    Text("Loop videos")
                    Text("Loop all videos by default")
                }
                Toggle(isOn: $overlayNextPrevEnabled) {
                    Text("Previous and Next Buttons")
                    Text("Show previous and next video buttons on the video player overlay")
                }
                Toggle(isOn: $autoPipEnabled) {
                    Text("Auto Picture-in-Picture")
                    Text("Switch to picture-in-picture when you leave the app")
                }
                Section("Shorts") {
                    Picker("Playback mode", selection: $shortsPlaybackMode) {
                        ForEach(ShortsPlaybackMode.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    if shortsPlaybackMode == ShortsPlaybackMode.interval.rawValue {
                        Stepper("Next Short after \(shortsAutoScrollSeconds) seconds", value: $shortsAutoScrollSeconds, in: 5...20)
                    }
                    Picker("Shorts quality", selection: Binding(
                        get: { playerController.shortsMaxHeight },
                        set: { playerController.shortsMaxHeight = $0 }
                    )) {
                        ForEach(PlayerController.qualityOptions, id: \.self) { Text(verbatim: "\($0)p").tag($0) }
                    }
                    Picker("Shorts speed", selection: Binding(
                        get: { playerController.shortsRate },
                        set: { playerController.shortsRate = $0 }
                    )) {
                        ForEach(PlayerController.rateOptions, id: \.self) { Text(verbatim: "\($0.formatted())×").tag($0) }
                    }
                    Toggle("Hide watched Shorts", isOn: $hideWatchedShorts)
                        .help("Leave Shorts you finished out of the Shorts feed")
                }
                Picker("Double-click seek", selection: $doubleTapSeekSeconds) {
                    ForEach([5, 10, 15, 20, 30], id: \.self) { Text("\($0) seconds").tag($0) }
                    Text("Off").tag(0)
                }
                .help("How far a double click on either side of the video jumps")
                Picker("Seek zone width", selection: $doubleTapSeekZone) {
                    Text("Normal (thirds)").tag("NORMAL")
                    Text("Narrow (quarters)").tag("NARROW")
                }
                .help("How much of each side a double click seeks on")
                Picker("Seek indicator", selection: $seekIndicatorStyle) {
                    Text("Classic").tag("DOME")
                    Text("Pill").tag("PILL")
                }
                .help("How double-click seeking shows on the video")
                Toggle(isOn: $ambientMode) {
                    Text("Ambient mode")
                    Text("Fills black bars with the video's colors")
                }
                Toggle(isOn: $ambientGlow) {
                    Text("Ambient glow")
                    Text("The video's colors glow around the player")
                }
                Picker("Ambient motion", selection: $ambientResponsive) {
                    Text("Smooth").tag(false)
                    Text("Responsive").tag(true)
                }
                .disabled(!ambientMode && !ambientGlow)
                .help("How quickly the colors follow the video")
                Toggle(isOn: $breakReminder) {
                    Text("Break Reminder")
                    Text("Take regular breaks while watching")
                }
                Picker("Break frequency", selection: $breakFrequency) {
                    ForEach([5, 10, 15, 20, 30, 45, 60, 90, 120], id: \.self) { Text("Every \($0) minutes").tag($0) }
                }
                .disabled(!breakReminder)
                Picker("Skip length", selection: $skipSeconds) {
                    ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) seconds").tag($0) }
                }
                Toggle("Frame step buttons", isOn: $frameStepButtons)
                    .help("Show step-back and step-forward arrows while paused")
                Toggle("Show related videos", isOn: $showRelatedVideos)
                    .help("The Up next list under a video")
                Toggle("Comments", isOn: $commentsEnabled)
                Toggle("Comments preview", isOn: $commentsPreview)
                    .help("Show the newest comment on the video page")
                    .disabled(!commentsEnabled)
                Picker("Cards per row", selection: $feedColumns) {
                    ForEach(FeedColumns.allCases, id: \.rawValue) { columns in
                        Text(columns.fixedCount.map(String.init) ?? "Auto").tag(columns.rawValue)
                    }
                }
                .help("Auto fits the window. Pick a number to fix it.")
                Picker("Mini player size", selection: $miniPlayerScale) {
                    Text("Small").tag(0.35)
                    Text("Normal").tag(0.45)
                    Text("Large").tag(0.55)
                }
                Toggle("Skip buttons on the mini player", isOn: $miniPlayerShowSkipControls)
                Toggle(isOn: $returnYouTubeDislike) {
                    Text("Return YouTube Dislike")
                    Text("Show dislike counts from Return YouTube Dislike")
                }
                    .help("Counts from Return YouTube Dislike")
                Toggle("DeArrow", isOn: $dearrowEnabled)
                    .help("Replace clickbait thumbnails and titles with community-made ones (dearrow.ajay.app)")
                Toggle("DeArrow: thumbnails only", isOn: $dearrowThumbnailsOnly)
                    .disabled(!dearrowEnabled)
                    .help("Keep the original titles")
            }
            .tabItem { Label("Playback", systemImage: "play.rectangle") }

            PlayerSettingsView()
                .tabItem { Label("Player", systemImage: "slider.horizontal.below.rectangle") }

            SponsorBlockSettingsView()
                .tabItem { Label("SponsorBlock", systemImage: "shield") }

            CaptionSettingsView()
                .tabItem { Label("Subtitles", systemImage: "captions.bubble") }
            HomeSettings()
                .tabItem { Label("Home", systemImage: "house") }

            ActionButtonsSettings()
                .tabItem { Label("Buttons", systemImage: "hand.thumbsup") }

            Form {
                LabeledContent("Videos learned from", value: library.totalInteractions.formatted())
                LabeledContent("Top interests", value: library.topInterests(limit: 5).joined(separator: ", "))
                Button("Reset Recommendations…", role: .destructive) { confirmingReset = true }
            }
            .tabItem { Label("Recommendations", systemImage: "sparkles") }
            .onAppear { library.refreshSharedStats() }
            .confirmationDialog("Reset what FlowNeuro has learned?", isPresented: $confirmingReset) {
                Button("Reset", role: .destructive) { library.resetRecommendations() }
            } message: {
                Text("Your subscriptions and history stay. Home starts learning from scratch.")
            }

            Form {
                Toggle("Hide watched videos", isOn: $hideWatchedSubscriptions)
                Toggle("Hide unplayable videos", isOn: $hideUnplayableSubscriptions)
                    .help("Hide videos YouTube wouldn't play for you (removed, private or region-locked)")
                Toggle("Refresh on launch", isOn: $refreshSubscriptionsOnLaunch)
                    .help("Otherwise subscriptions load the first time you open them")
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
            .tabItem { Label("Subscriptions", systemImage: "play.square.stack") }

            Form {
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
            .tabItem { Label("Blocked", systemImage: "nosign") }

            BackupSettingsView()
                .tabItem { Label("Backup", systemImage: "externaldrive") }

            Form {
                Text("Link this Mac to the Flow Android app. Coming in step 4.")
                    .foregroundStyle(.secondary)
            }
            .tabItem { Label("Sync", systemImage: "arrow.triangle.2.circlepath") }
        }
        .formStyle(.grouped)
        .frame(width: 640, height: 520)
    }
}

/// Android's Home settings, with its starting values.
private struct HomeSettings: View {
    @AppStorage("homeSubscriptionsEnabled") private var subscriptionsOnHome = true
    @AppStorage("homeShortsShelfEnabled") private var shortsShelf = true
    @AppStorage("homeChipsEnabled") private var chipsEnabled = true
    @AppStorage("homeFeedEnabled") private var feedEnabled = true
    @AppStorage("homeViewMode") private var viewMode = "GRID"
    @AppStorage("continueWatchingEnabled") private var continueWatching = true
    @AppStorage("homeNewVideosButtonEnabled") private var newVideosButton = true
    @AppStorage("hideWatchedVideosFromHome") private var hideWatched = false
    @AppStorage("watchedThreshold") private var watchedThreshold = "ALMOST_FINISHED"
    @AppStorage("refreshHomeOnReselect") private var refreshOnReselect = true
    @AppStorage("feedAutoplay") private var feedAutoplay = "OFF"
    @AppStorage("trendingRegion") private var region = "US"
    @Environment(LibraryModel.self) private var library

    private var regions: [(code: String, name: String)] {
        SharedHome.regionCodes
            .map { (code: $0, name: Locale.current.localizedString(forRegionCode: $0) ?? $0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        Form {
            Picker("Content region", selection: $region) {
                ForEach(regions, id: \.code) { Text($0.name).tag($0.code) }
            }
            .onChange(of: region) { library.updateHome() }
            Toggle("Refresh Home when you choose it again", isOn: $refreshOnReselect)
            Toggle(isOn: $feedEnabled) {
                Text("Enable Home feed")
                Text("Show recommendations on Home")
            }
            Picker("Layout", selection: $viewMode) {
                Text("Grid").tag("GRID")
                Text("List").tag("LIST")
            }
            Picker(selection: $feedAutoplay) {
                Text("Off").tag("OFF")
                Text("Wi-Fi only").tag("WIFI_ONLY")
                Text("Always").tag("ALWAYS")
            } label: {
                Text("Autoplay on Home")
                Text("Plays the video you stop on, muted, right in the feed")
            }
            Toggle(isOn: $subscriptionsOnHome) {
                Text("Subscriptions on Home")
                Text("Mix videos from channels you follow into Home")
            }
            Toggle(isOn: $chipsEnabled) {
                Text("Home chips")
                Text("Show the row of chips above the feed")
            }
            Toggle("Home screen shorts shelf", isOn: $shortsShelf)
            Toggle("Continue watching", isOn: $continueWatching)
            Toggle(isOn: $newVideosButton) {
                Text("New videos button")
                Text("Show a button when a fresher feed is ready")
            }
            Toggle("Hide watched videos from Home", isOn: $hideWatched)
            Picker("Mark as watched when", selection: $watchedThreshold) {
                Text("90% played").tag("PERCENT_90")
                Text("95% played").tag("PERCENT_95")
                Text("99% played").tag("PERCENT_99")
                Text("Almost finished (last minute)").tag("ALMOST_FINISHED")
            }
        }
    }
}
