import SwiftUI

/// The Settings window (Flow > Settings…, or ⌘,).
///
/// `@AppStorage` saves a value in UserDefaults automatically, so it survives
/// relaunches with no extra code.
struct SettingsView: View {
    @AppStorage("sponsorBlockEnabled") private var sponsorBlockEnabled = true
    @AppStorage("preferredQuality") private var preferredQuality = "1080p"
    // Every default below matches Android Flow's.
    @AppStorage("dearrowEnabled") private var dearrowEnabled = false
    @AppStorage("dearrowThumbnailsOnly") private var dearrowThumbnailsOnly = false
    @AppStorage("skipSeconds") private var skipSeconds = 10
    @AppStorage("returnYouTubeDislike") private var returnYouTubeDislike = true
    @AppStorage("miniPlayerScale") private var miniPlayerScale = 0.45
    @AppStorage("miniPlayerShowSkipControls") private var miniPlayerShowSkipControls = false
    @AppStorage("frameStepButtons") private var frameStepButtons = false
    @AppStorage("showRelatedVideos") private var showRelatedVideos = true
    @AppStorage("hideWatchedSubscriptions") private var hideWatchedSubscriptions = false
    @AppStorage("hideUnplayableSubscriptions") private var hideUnplayableSubscriptions = false
    @AppStorage("refreshSubscriptionsOnLaunch") private var refreshSubscriptionsOnLaunch = false
    @Environment(PlayerController.self) private var playerController
    @Environment(LibraryModel.self) private var library
    @State private var confirmingReset = false

    var body: some View {
        TabView {
            Form {
                Picker("Preferred quality", selection: $preferredQuality) {
                    ForEach(PlayerController.qualityOptions, id: \.self) { Text(verbatim: "\($0)p").tag("\($0)p") }
                }
                Toggle("Autoplay next video", isOn: Binding(
                    get: { playerController.autoplay },
                    set: { playerController.autoplay = $0 }
                ))
                Toggle("Skip sponsors with SponsorBlock", isOn: $sponsorBlockEnabled)
                Picker("Skip length", selection: $skipSeconds) {
                    ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) seconds").tag($0) }
                }
                Toggle("Show frame-step buttons", isOn: $frameStepButtons)
                    .help("Adds previous and next frame buttons to the player")
                Toggle("Show related videos", isOn: $showRelatedVideos)
                    .help("The Up next list under a video")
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

            ActionButtonsSettings()
                .tabItem { Label("Buttons", systemImage: "hand.thumbsup") }

            Form {
                LabeledContent("Videos learned from", value: library.totalInteractions.formatted())
                LabeledContent("Top interests", value: library.topInterests(limit: 5).joined(separator: ", "))
                Button("Reset Recommendations…", role: .destructive) { confirmingReset = true }
            }
            .tabItem { Label("Recommendations", systemImage: "sparkles") }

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
            .onAppear { library.refreshSharedStats() }
            .confirmationDialog("Reset what FlowNeuro has learned?", isPresented: $confirmingReset) {
                Button("Reset", role: .destructive) { library.resetRecommendations() }
            } message: {
                Text("Your subscriptions and history stay. Home starts learning from scratch.")
            }

            Form {
                Text("Link this Mac to the Flow Android app. Coming in step 4.")
                    .foregroundStyle(.secondary)
            }
            .tabItem { Label("Sync", systemImage: "arrow.triangle.2.circlepath") }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 260)
    }
}
