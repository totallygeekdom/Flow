import SwiftUI
import FlowCore

extension SettingsPage {
    static let playback = SettingsPage(
        id: "playback", title: "Player & playback", symbol: "play.circle",
        settings: [
            PlaybackSettings.autoplay, PlaybackSettings.queueAutoplay, PlaybackSettings.loop,
            PlaybackSettings.relatedVideos, PlaybackSettings.actionButtons,
            PlaybackSettings.shortsMode, PlaybackSettings.shortsInterval, PlaybackSettings.shortsSpeed,
            PlaybackSettings.nextPrevious, PlaybackSettings.seekDuration,
        ]
    ) { PlaybackSettings() }
}

struct PlaybackSettings: View {
    static let autoplay = SettingInfo("Autoplay related videos", "Play a suggested video when nothing is queued")
    static let queueAutoplay = SettingInfo("Autoplay queued videos", "Play the next video in a playlist or Watch Later",
                                           keywords: ["autoplay"])
    static let loop = SettingInfo("Global Video Loop", "Loop all videos by default", keywords: ["repeat"])
    static let relatedVideos = SettingInfo("Show related videos", "Display related videos below the video player",
                                           keywords: ["up next"])
    static let actionButtons = SettingInfo("Action buttons", "Choose and order the buttons under a video",
                                           keywords: ["share", "like", "download", "save", "copy link", "note", "icon-only"])
    static let shortsMode = SettingInfo("Shorts Playback Mode")
    static let shortsInterval = SettingInfo("Next Short after", keywords: ["shorts", "auto scroll"])
    static let shortsSpeed = SettingInfo("Shorts speed")
    static let nextPrevious = SettingInfo("Previous and Next Buttons",
                                          "Show previous and next video buttons on the video player overlay")
    static let seekDuration = SettingInfo("Seek Duration", "How far the skip buttons and arrow keys jump",
                                          keywords: ["double tap", "skip length"])

    @Environment(PlayerController.self) private var player
    @AppStorage("queueAutoplayEnabled") private var queueAutoplayEnabled = true
    @AppStorage("overlayNextPrevEnabled") private var overlayNextPrevEnabled = true
    @AppStorage("showRelatedVideos") private var showRelatedVideos = true
    @AppStorage("shortsPlaybackMode") private var shortsPlaybackMode = "loop"
    @AppStorage("shortsAutoScrollSeconds") private var shortsAutoScrollSeconds = 10
    @AppStorage("skipSeconds") private var skipSeconds = 10
    @State private var editingButtons = false

    var body: some View {
        // Lets `$player.…` bind to the player, so a change applies to the video that's playing.
        @Bindable var player = player
        Form {
            Section("Playback") {
                SettingToggle(Self.autoplay, isOn: $player.autoplay)
                    .disabled(player.isLooping)
                SettingToggle(Self.queueAutoplay, isOn: $queueAutoplayEnabled)
                    .disabled(player.isLooping)
                // As on Android, looping switches related autoplay off.
                SettingToggle(Self.loop, isOn: Binding(
                    get: { player.isLooping },
                    set: { player.isLooping = $0; if $0 { player.autoplay = false } }
                ))
            }
            Section("Watch page") {
                SettingToggle(Self.relatedVideos, isOn: $showRelatedVideos)
                LabeledContent {
                    Button("Choose…") { editingButtons = true }
                } label: {
                    SettingLabel(Self.actionButtons)
                }
                .id(Self.actionButtons.title)
            }
            Section("Shorts player") {
                SettingPicker(Self.shortsMode, selection: $shortsPlaybackMode) {
                    ForEach(ShortsPlaybackMode.allCases) { Text($0.title).tag($0.rawValue) }
                }
                if shortsPlaybackMode == ShortsPlaybackMode.interval.rawValue {
                    Stepper("Next Short after \(shortsAutoScrollSeconds) seconds", value: $shortsAutoScrollSeconds, in: 5...20)
                        .id(Self.shortsInterval.title)
                }
                SettingPicker(Self.shortsSpeed, selection: $player.shortsRate) {
                    ForEach(PlayerController.rateOptions, id: \.self) { Text(verbatim: "\($0.formatted())×").tag($0) }
                }
            }
            Section("Player buttons") {
                SettingToggle(Self.nextPrevious, isOn: $overlayNextPrevEnabled)
            }
            Section("Gestures") {
                SettingPicker(Self.seekDuration, selection: $skipSeconds) {
                    ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) seconds").tag($0) }
                }
            }
        }
        .sheet(isPresented: $editingButtons) { ActionButtonsSheet() }
    }
}
