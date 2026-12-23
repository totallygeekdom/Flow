import SwiftUI
import FlowCore

extension SettingsPage {
    static let playback = SettingsPage(
        id: "playback", title: "Player & playback", symbol: "play.circle",
        settings: [
            PlaybackSettings.autoplay, PlaybackSettings.queueAutoplay, PlaybackSettings.loop,
            PlaybackSettings.autoCaptions, PlaybackSettings.subtitleLanguage, PlaybackSettings.subtitleStyle,
            PlaybackSettings.relatedVideos, PlaybackSettings.actionButtons,
            PlaybackSettings.comments, PlaybackSettings.commentsPreview,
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
    static let autoCaptions = SettingInfo("Turn Captions On Automatically", "Turn on captions in your preferred language",
                                          keywords: ["subtitles"])
    static let subtitleLanguage = SettingInfo("Preferred Subtitle Language",
                                              "Captions open in this language when available. Otherwise Flow translates an existing track.",
                                              keywords: ["captions"])
    static let subtitleStyle = SettingInfo("Subtitle Customization", "How captions look",
                                           keywords: ["font size", "color", "captions", "bold"])
    static let comments = SettingInfo("Comments", "Show comments under videos")
    static let commentsPreview = SettingInfo("Comments preview", "Show the latest comment inside the comments card")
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
    @AppStorage("autoEnableSubtitles") private var autoEnableSubtitles = false
    @AppStorage("preferredSubtitleLanguage") private var preferredSubtitleLanguage = "none"
    @AppStorage("commentsEnabled") private var commentsEnabled = true
    @AppStorage("commentsPreviewEnabled") private var commentsPreviewEnabled = true
    @State private var editingButtons = false
    @State private var editingSubtitles = false

    /// The languages Android offers (LanguageCatalog), named by the Mac.
    private static let languages: [(code: String, name: String)] = """
        af sq am ar hy az bn eu be bs bg my ca zh hr cs da nl en et fil fi fr gl ka de el gu ha he hi hu is \
        id it ja kn kk km ko ky lo lv lt mk ms ml mr mn ne
        """
        .split(separator: " ")
        .map { code -> (code: String, name: String) in
            let code = String(code)
            return (code, Locale.current.localizedString(forLanguageCode: code) ?? code)
        }
        .sorted { $0.name < $1.name }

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
            Section("Language and captions") {
                SettingToggle(Self.autoCaptions, isOn: $autoEnableSubtitles)
                SettingPicker(Self.subtitleLanguage, selection: $preferredSubtitleLanguage) {
                    Text("No preference").tag("none")
                    ForEach(Self.languages, id: \.code) { Text($0.name).tag($0.code) }
                }
                LabeledContent {
                    Button("Customize…") { editingSubtitles = true }
                } label: {
                    SettingLabel(Self.subtitleStyle)
                }
                .id(Self.subtitleStyle.title)
            }
            Section("Watch page") {
                SettingToggle(Self.relatedVideos, isOn: $showRelatedVideos)
                LabeledContent {
                    Button("Choose…") { editingButtons = true }
                } label: {
                    SettingLabel(Self.actionButtons)
                }
                .id(Self.actionButtons.title)
                SettingToggle(Self.comments, isOn: $commentsEnabled)
                SettingToggle(Self.commentsPreview, isOn: $commentsPreviewEnabled)
                    .disabled(!commentsEnabled)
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
        .sheet(isPresented: $editingSubtitles) { SubtitleStyleSheet() }
    }
}
