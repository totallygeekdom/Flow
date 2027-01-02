import SwiftUI
import FlowCore

extension SettingsPage {
    static let playback = SettingsPage(
        id: "playback", title: "Player & playback", symbol: "play.circle",
        settings: [
            PlaybackSettings.startPaused, PlaybackSettings.openFullscreen, PlaybackSettings.autoplay,
            PlaybackSettings.queueAutoplay, PlaybackSettings.countdown, PlaybackSettings.loop,
            PlaybackSettings.pauseWhenMuted, PlaybackSettings.rewind, PlaybackSettings.rewindPause,
            PlaybackSettings.sleepCloses, PlaybackSettings.rememberSpeed, PlaybackSettings.speedPerChannel,
            PlaybackSettings.customSpeeds, PlaybackSettings.speedSlider, PlaybackSettings.holdSpeed,
            PlaybackSettings.autoPip, PlaybackSettings.autoCaptions, PlaybackSettings.subtitleLanguage,
            PlaybackSettings.subtitleStyle, PlaybackSettings.relatedVideos, PlaybackSettings.actionButtons,
            PlaybackSettings.comments, PlaybackSettings.commentsPreview, PlaybackSettings.commentGifs, PlaybackSettings.commentGifsWifiOnly, PlaybackSettings.liveChat, PlaybackSettings.titleLines, PlaybackSettings.normalizeVolume, PlaybackSettings.stableVolume, PlaybackSettings.audioQuality, PlaybackSettings.skipSilence, PlaybackSettings.equalizer, PlaybackSettings.hashtags, PlaybackSettings.relatedCollections, PlaybackSettings.audioLanguage, PlaybackSettings.disableShortsPlayer, PlaybackSettings.shortsSuggestion, PlaybackSettings.shortsMode, PlaybackSettings.shortsContinue, PlaybackSettings.shortsBackground,
            PlaybackSettings.shortsPictureInPicture, PlaybackSettings.shortsPlayerUI,
            PlaybackSettings.shortsInterval, PlaybackSettings.shortsSpeed, PlaybackSettings.castButton, PlaybackSettings.airPlayButton,
            PlaybackSettings.captionsButton, PlaybackSettings.pipButton, PlaybackSettings.autoplayButton,
            PlaybackSettings.sleepTimerButton, PlaybackSettings.speedIndicator,
            PlaybackSettings.commentsButton, PlaybackSettings.sponsorBlockButton,
            PlaybackSettings.nextPrevious, PlaybackSettings.doubleTapSeek, PlaybackSettings.seekZone,
            PlaybackSettings.seekIndicator, PlaybackSettings.seekDuration,
        ]
    ) { PlaybackSettings() }
}

struct PlaybackSettings: View {
    static let startPaused = SettingInfo("Start videos paused", "Open a video without playing it until you press play")
    static let openFullscreen = SettingInfo("Open videos in fullscreen", "A video you open starts in fullscreen")
    static let autoplay = SettingInfo("Autoplay related videos", "Play a suggested video when nothing is queued")
    static let queueAutoplay = SettingInfo("Autoplay queued videos", "Play the next video in a playlist or Watch Later", keywords: ["autoplay"])
    static let countdown = SettingInfo("Autoplay delay", "Count down before the next video starts", keywords: ["autoplay", "countdown"])
    static let loop = SettingInfo("Global Video Loop", "Loop all videos by default", keywords: ["repeat"])
    static let pauseWhenMuted = SettingInfo("Pause video when muted", "Resume when the volume comes back")
    static let rewind = SettingInfo("Rewind on resume", "Jump back when a paused video plays again")
    static let rewindPause = SettingInfo("Minimum pause", "Rewind only after a pause this long", keywords: ["rewind"])
    static let sleepCloses = SettingInfo("Close app when timer ends", keywords: ["sleep timer"])
    static let rememberSpeed = SettingInfo("Remember Playback Speed", "Apply the last used playback speed to videos")
    static let speedPerChannel = SettingInfo("Remember speed per channel", "Each channel starts at the speed you last chose")
    static let customSpeeds = SettingInfo("Custom Playback Speeds", "Set your own speed presets for the player", keywords: ["speed presets"])
    static let speedSlider = SettingInfo("Speed Slider Mode", "Use a continuous slider to set any playback speed")
    static let holdSpeed = SettingInfo("Long-press Playback Speed", "The speed while you hold the mouse button on the video")
    static let autoPip = SettingInfo("Auto Picture-in-Picture", "Switch to picture-in-picture when you leave the app", keywords: ["pip"])
    static let autoCaptions = SettingInfo("Turn Captions On Automatically", "Turn on captions in your preferred language", keywords: ["subtitles"])
    static let subtitleLanguage = SettingInfo("Preferred Subtitle Language", "Captions open in this language when available. Otherwise Flow translates an existing track.", keywords: ["captions"])
    static let audioLanguage = SettingInfo("Preferred Audio Language", "Dubbed videos start in this language when they have it", keywords: ["dub", "track"])
    static let hashtags = SettingInfo("Hashtags Above Title", "Show a video's hashtags over its title")
    static let relatedCollections = SettingInfo("Playlists and Shorts in Related", "Show playlists, Mixes and Shorts shelves among related videos")
    static let normalizeVolume = SettingInfo("Normalize volume", "Turn loud videos down to the same level, like youtube.com", keywords: ["loudness", "audio"])
    static let skipSilence = SettingInfo("Skip Silence", "Skip parts with no audio", keywords: ["audio"])
    static let equalizer = SettingInfo("Equalizer", "Presets, bands and AutoEQ import", keywords: ["equaliser", "eq", "audio", "bass", "treble", "autoeq", "preamp", "sound", "spatial", "surround"])
    static let audioQuality = SettingInfo("Video audio quality",
                                          "Lower quality uses less data. Shorts, live streams and downloads are not affected.",
                                          keywords: ["sound", "bitrate", "data"])
    static let stableVolume = SettingInfo("Stable volume", "Even out loud and quiet parts", keywords: ["drc", "audio"])
    static let titleLines = SettingInfo("Video Title Lines", "Maximum number of lines for the title under a video")
    static let subtitleStyle = SettingInfo("Subtitle Customization", "How captions look", keywords: ["font size", "color", "captions", "bold"])
    static let relatedVideos = SettingInfo("Show related videos", "Display related videos below the video player", keywords: ["up next"])
    static let actionButtons = SettingInfo("Action buttons", "Choose and order the buttons under a video", keywords: ["share", "like", "download", "save", "copy link", "note", "icon-only"])
    static let comments = SettingInfo("Comments", "Show comments under videos")
    static let commentsPreview = SettingInfo("Comments preview", "In a narrow window, fold comments to the latest one until you open them")
    static let commentGifs = SettingInfo("Comment GIFs", "Show the GIFs and pictures in comments")
    static let commentGifsWifiOnly = SettingInfo("GIFs on Wi-Fi only", "Click to load them on a hotspot")
    static let liveChat = SettingInfo("Live chat", "Show the chat of live streams and its replay")
    static let disableShortsPlayer = SettingInfo("Disable Shorts Player", "Play Shorts in the regular video player")
    static let shortsSuggestion = SettingInfo("Shorts player suggestion", "Ask before opening videos under 2 minutes as Shorts")
    static let shortsMode = SettingInfo("Shorts Playback Mode")
    static let shortsPlayerUI = SettingInfo("Shorts player UI",
                                            "Simple makes Subscribe a small square over the video")
    static let shortsBackground = SettingInfo("Shorts Background Play",
                                              "Continue playing Shorts when app is in background")
    static let shortsPictureInPicture = SettingInfo("Shorts Picture-in-Picture",
                                                    "Keep the Short in a floating window when you leave")
    static let shortsContinue = SettingInfo("Continue with recommendations",
                                            "Keep playing recommended Shorts when a queue ends")
    static let shortsInterval = SettingInfo("Next Short after", keywords: ["shorts", "auto scroll"])
    static let shortsSpeed = SettingInfo("Shorts speed")
    static let castButton = SettingInfo("Cast Button", "Show cast button on the video player overlay. It shares one button with AirPlay.", keywords: ["tv", "dlna"])
    static let airPlayButton = SettingInfo("AirPlay Button", "Show AirPlay in the video player's cast menu. It sends only the sound of most videos.", keywords: ["cast"])
    static let captionsButton = SettingInfo("Closed Captions Button", "Show CC button on the video player overlay")
    static let pipButton = SettingInfo("Picture-in-Picture Button", "Show PiP button on the video player overlay")
    static let autoplayButton = SettingInfo("Autoplay Toggle", "Show autoplay toggle on the video player overlay")
    static let sleepTimerButton = SettingInfo("Sleep Timer Button", "Show sleep timer button on the video player overlay")
    static let speedIndicator = SettingInfo("Playback Speed Indicator", "Show the current speed on the video player overlay")
    static let commentsButton = SettingInfo("Comments Button", "Open comments in a side panel in fullscreen")
    static let sponsorBlockButton = SettingInfo("SponsorBlock Button", "Shown when SponsorBlock is on and the video has segments")
    static let nextPrevious = SettingInfo("Previous and Next Buttons", "Show previous and next video buttons on the video player overlay")
    static let doubleTapSeek = SettingInfo("Double-Tap Seek Duration", "How far a double click on either side of the video jumps", keywords: ["double click"])
    static let seekZone = SettingInfo("Seek Zone Width", "How much of each side a double click seeks on")
    static let seekIndicator = SettingInfo("Seek indicator", "How double-click seeking shows on the video")
    static let seekDuration = SettingInfo("Seek Duration", "How far the skip buttons and arrow keys jump", keywords: ["skip length"])

    @Environment(PlayerController.self) private var player
    @AppStorage("startVideosPaused") private var startPaused = false
    @AppStorage("openVideosFullscreen") private var openFullscreen = false
    @AppStorage("queueAutoplayEnabled") private var queueAutoplayEnabled = true
    @AppStorage("autoplayCountdownSeconds") private var countdown = 0
    @AppStorage("pauseVideoWhenMuted", store: .standard) private var pauseWhenMuted = false
    @AppStorage("resumeRewindSeconds", store: .standard) private var rewind = 0
    @AppStorage("resumeRewindMinPauseSeconds", store: .standard) private var rewindPause = 30
    @AppStorage("sleepTimerCloseAppOnExpiry") private var sleepCloses = false
    @AppStorage("rememberPlaybackSpeed") private var rememberSpeed = false
    @AppStorage("speedPerChannel") private var speedPerChannel = false
    @AppStorage("customSpeedsEnabled") private var customSpeeds = false
    @AppStorage("customSpeedPresets") private var customPresets = ""
    @AppStorage("speedSliderEnabled") private var speedSlider = false
    @AppStorage("longPressPlaybackSpeed", store: .standard) private var holdSpeed = 2.0
    @AppStorage("autoPipEnabled") private var autoPip = true
    @AppStorage("autoEnableSubtitles") private var autoEnableSubtitles = false
    @AppStorage("preferredSubtitleLanguage") private var preferredSubtitleLanguage = "none"
    @AppStorage("showRelatedVideos") private var showRelatedVideos = true
    @AppStorage("commentsEnabled") private var commentsEnabled = true
    @AppStorage("commentsPreviewEnabled") private var commentsPreviewEnabled = true
    @AppStorage("liveChatEnabled") private var liveChatEnabled = true
    @AppStorage("shortsPlaybackMode") private var shortsPlaybackMode = "loop"
    @AppStorage("shortsAutoScrollSeconds") private var shortsAutoScrollSeconds = 10
    @AppStorage("shortsQueueContinuesIntoFeed") private var shortsContinue = true
    @AppStorage("shortsBackgroundPlay") private var shortsBackgroundPlay = false
    @AppStorage("shortsPipEnabled") private var shortsPip = false
    @AppStorage("shortsPlayerUiMode") private var shortsPlayerUI = "DEFAULT"
    @AppStorage("overlayCastEnabled", store: .standard) private var castButton = true
    @AppStorage("airPlayButtonEnabled") private var airPlayButton = true
    @AppStorage("overlayCcEnabled", store: .standard) private var captionsButton = false
    @AppStorage("overlayPipEnabled", store: .standard) private var pipButton = false
    @AppStorage("preferredAudioLanguage") private var preferredAudioLanguage = "original"
    @AppStorage("videoTitleMaxLines") private var titleLines = 1
    @AppStorage("videoVolumeNormalization") private var normalizeVolume = true
    @AppStorage("videoStableVolume") private var stableVolume = false
    @AppStorage("videoAudioQuality") private var audioQuality = "High"
    @AppStorage("skipSilenceEnabled") private var skipSilence = false
    @State private var editingEqualizer = false
    @AppStorage("commentGifsEnabled") private var commentGifs = true
    @AppStorage("commentGifsWifiOnly", store: .standard) private var commentGifsWifiOnly = false
    @AppStorage("disableShortsPlayer") private var disableShortsPlayer = false
    @AppStorage("shortsPlayerPrompt") private var shortsSuggestion = true
    @AppStorage("shortsContentEnabled") private var shortsContent = true
    @AppStorage("hashtagsAboveTitle") private var hashtagsAboveTitle = true
    @AppStorage("showRelatedCollections") private var showRelatedCollections = true
    @AppStorage("overlayAutoplayEnabled", store: .standard) private var autoplayButton = false
    @AppStorage("overlaySleepTimerEnabled", store: .standard) private var sleepTimerButton = true
    @AppStorage("overlaySpeedIndicatorEnabled", store: .standard) private var speedIndicator = false
    @AppStorage("overlayCommentsEnabled", store: .standard) private var commentsButton = true
    @AppStorage("overlaySponsorBlockEnabled", store: .standard) private var sponsorBlockButton = true
    @AppStorage("overlayNextPrevEnabled", store: .standard) private var overlayNextPrevEnabled = true
    @AppStorage("doubleTapSeekSeconds", store: .standard) private var doubleTapSeek = 10
    @AppStorage("doubleTapSeekZone", store: .standard) private var seekZone = "NORMAL"
    @AppStorage("seekIndicatorStyle", store: .standard) private var seekIndicator = "DOME"
    @AppStorage("skipSeconds", store: .standard) private var skipSeconds = 10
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

    // One property per section keeps each piece small enough for the compiler to type-check.
    var body: some View {
        Form {
            playbackSection
            speedSection
            pipSection
            captionsSection
            watchPageSection
            shortsSection
            buttonsSection
            gesturesSection
        }
        .sheet(isPresented: $editingButtons) { ActionButtonsSheet() }
        .sheet(isPresented: $editingSubtitles) { SubtitleStyleSheet() }
    }

    private var playbackSection: some View {
        // Lets `$player.…` bind to the player, so a change applies to the video that's playing.
        @Bindable var player = player
        return Section("Playback") {
            SettingToggle(Self.startPaused, isOn: $startPaused)
            SettingToggle(Self.openFullscreen, isOn: $openFullscreen)
            SettingToggle(Self.autoplay, isOn: $player.autoplay)
                .disabled(player.isLooping)
            SettingToggle(Self.queueAutoplay, isOn: $queueAutoplayEnabled)
                .disabled(player.isLooping)
            SettingPicker(Self.countdown, selection: $countdown) {
                Text("None (switch immediately)").tag(0)
                ForEach([3, 5, 10, 15, 20, 30], id: \.self) { Text("\($0) seconds").tag($0) }
            }
            // As on Android, looping switches related autoplay off.
            SettingToggle(Self.loop, isOn: Binding(
                get: { player.isLooping },
                set: { player.isLooping = $0; if $0 { player.autoplay = false } }
            ))
            SettingToggle(Self.pauseWhenMuted, isOn: $pauseWhenMuted)
            SettingPicker(Self.rewind, selection: $rewind) {
                Text("Off").tag(0)
                ForEach(Array(stride(from: 5, through: 30, by: 5)), id: \.self) { Text("\($0) seconds").tag($0) }
            }
            SettingPicker(Self.rewindPause, selection: $rewindPause) {
                Text("Any pause").tag(0)
                ForEach(Array(stride(from: 15, through: 300, by: 15)), id: \.self) { Text(Self.duration($0)).tag($0) }
            }
            .disabled(rewind == 0)
            SettingToggle(Self.sleepCloses, isOn: $sleepCloses)
        }
    }

    private var speedSection: some View {
        Section("Speed") {
            SettingToggle(Self.rememberSpeed, isOn: $rememberSpeed)
            SettingToggle(Self.speedPerChannel, isOn: $speedPerChannel)
            SettingToggle(Self.customSpeeds, isOn: $customSpeeds)
            if customSpeeds {
                TextField("Speed Presets", text: $customPresets, prompt: Text("0.8, 1, 1.3, 2"))
                    .tooltip("Speeds from 0.1 to 10, separated by commas")
            }
            SettingToggle(Self.speedSlider, isOn: $speedSlider)
            SettingPicker(Self.holdSpeed, selection: $holdSpeed) {
                Text("Off").tag(0.0)
                ForEach([0.3, 0.5, 0.75, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0], id: \.self) {
                    Text("\($0.formatted())×").tag($0)
                }
            }
        }
    }

    private var pipSection: some View {
        Section("Picture-in-picture and mini player") {
            SettingToggle(Self.autoPip, isOn: $autoPip)
        }
    }

    private var captionsSection: some View {
        Group {
        Section("Audio effects") {
            SettingToggle(Self.normalizeVolume, isOn: $normalizeVolume)
            SettingToggle(Self.stableVolume, isOn: $stableVolume)
            SettingPicker(Self.audioQuality, selection: $audioQuality) {
                ForEach(PlayerInfo.AudioQuality.allCases, id: \.rawValue) { Text($0.rawValue).tag($0.rawValue) }
            }
            SettingToggle(Self.skipSilence, isOn: $skipSilence)
            LabeledContent {
                Button("Edit…") { editingEqualizer = true }
            } label: {
                SettingLabel(Self.equalizer)
            }
            .id(Self.equalizer.title)
            .sheet(isPresented: $editingEqualizer) { EqualizerSheet(twoPane: false) }
        }

        Section("Language and captions") {
            SettingPicker(Self.audioLanguage, selection: $preferredAudioLanguage) {
                Text("Original").tag("original")
                ForEach(Self.languages, id: \.code) { Text($0.name).tag($0.code) }
            }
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
        }
    }

    private var watchPageSection: some View {
        Section("Watch page") {
            SettingPicker(Self.titleLines, selection: $titleLines) {
                Text("1").tag(1)
                Text("2").tag(2)
                Text("3").tag(3)
                Text("Unlimited").tag(0)
            }
            SettingToggle(Self.relatedVideos, isOn: $showRelatedVideos)
            SettingToggle(Self.relatedCollections, isOn: $showRelatedCollections)
                .disabled(!showRelatedVideos)
            SettingToggle(Self.hashtags, isOn: $hashtagsAboveTitle)
            LabeledContent {
                Button("Choose…") { editingButtons = true }
            } label: {
                SettingLabel(Self.actionButtons)
            }
            .id(Self.actionButtons.title)
            SettingToggle(Self.comments, isOn: $commentsEnabled)
            SettingToggle(Self.commentsPreview, isOn: $commentsPreviewEnabled)
                .disabled(!commentsEnabled)
            SettingToggle(Self.commentGifs, isOn: $commentGifs)
                .disabled(!commentsEnabled)
            SettingToggle(Self.commentGifsWifiOnly, isOn: $commentGifsWifiOnly)
                .disabled(!commentsEnabled || !commentGifs)
            SettingToggle(Self.liveChat, isOn: $liveChatEnabled)
        }
    }

    private var shortsSection: some View {
        // Lets `$player.…` bind to the player, so a change applies to the video that's playing.
        @Bindable var player = player
        return Section("Shorts player") {
            // Switching Shorts off turns their player off too, as on Android.
            SettingToggle(Self.disableShortsPlayer, isOn: Binding(
                get: { disableShortsPlayer || !shortsContent },
                set: { disableShortsPlayer = $0 }
            ))
            .disabled(!shortsContent)
            SettingToggle(Self.shortsSuggestion, isOn: $shortsSuggestion)
                .disabled(!shortsContent || disableShortsPlayer)
            SettingToggle(Self.shortsContinue, isOn: $shortsContinue)
            SettingToggle(Self.shortsBackground, isOn: $shortsBackgroundPlay)
            SettingToggle(Self.shortsPictureInPicture, isOn: $shortsPip)
            SettingPicker(Self.shortsPlayerUI, selection: $shortsPlayerUI) {
                Text("Default").tag("DEFAULT")
                Text("Simple").tag("SIMPLE")
            }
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
    }

    private var buttonsSection: some View {
        Section("Player buttons") {
            SettingToggle(Self.castButton, isOn: $castButton)
            SettingToggle(Self.airPlayButton, isOn: $airPlayButton)
            SettingToggle(Self.captionsButton, isOn: $captionsButton)
            SettingToggle(Self.pipButton, isOn: $pipButton)
            SettingToggle(Self.autoplayButton, isOn: $autoplayButton)
            SettingToggle(Self.sleepTimerButton, isOn: $sleepTimerButton)
            SettingToggle(Self.speedIndicator, isOn: $speedIndicator)
            SettingToggle(Self.commentsButton, isOn: $commentsButton)
            SettingToggle(Self.sponsorBlockButton, isOn: $sponsorBlockButton)
            SettingToggle(Self.nextPrevious, isOn: $overlayNextPrevEnabled)
        }
    }

    private var gesturesSection: some View {
        Section("Gestures") {
            SettingPicker(Self.doubleTapSeek, selection: $doubleTapSeek) {
                ForEach([5, 10, 15, 20, 30], id: \.self) { Text("\($0) seconds").tag($0) }
                Text("Off").tag(0)
            }
            SettingPicker(Self.seekZone, selection: $seekZone) {
                Text("Normal (thirds)").tag("NORMAL")
                Text("Narrow (quarters)").tag("NARROW")
            }
            SettingPicker(Self.seekIndicator, selection: $seekIndicator) {
                Text("Classic").tag("DOME")
                Text("Pill").tag("PILL")
            }
            SettingPicker(Self.seekDuration, selection: $skipSeconds) {
                ForEach([5, 10, 15, 30], id: \.self) { Text("\($0) seconds").tag($0) }
            }
        }
    }

    private static func duration(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) seconds" }
        if seconds % 60 == 0 { return seconds == 60 ? "1 minute" : "\(seconds / 60) minutes" }
        return "\(seconds / 60) min \(seconds % 60) s"
    }
}
