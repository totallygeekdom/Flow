import SwiftUI

/// Settings > Player: Android's playback, speed and player button options, with its defaults.
struct PlayerSettingsView: View {
    @Environment(PlayerController.self) private var controller
    @AppStorage("scrubPreviewStyle") private var previewStyle = "STRIP"
    @AppStorage("startVideosPaused") private var startPaused = false
    @AppStorage("openVideosFullscreen") private var openFullscreen = false
    @AppStorage("pauseVideoWhenMuted") private var pauseWhenMuted = false
    @AppStorage("resumeRewindSeconds") private var rewind = 0
    @AppStorage("resumeRewindMinPauseSeconds") private var rewindPause = 30
    @AppStorage("autoplayCountdownSeconds") private var countdown = 0
    @AppStorage("sleepTimerCloseAppOnExpiry") private var sleepCloses = false

    @AppStorage("rememberPlaybackSpeed") private var rememberSpeed = false
    @AppStorage("speedPerChannel") private var speedPerChannel = false
    @AppStorage("speedSliderEnabled") private var speedSlider = false
    @AppStorage("customSpeedsEnabled") private var customSpeeds = false
    @AppStorage("customSpeedPresets") private var customPresets = ""
    @AppStorage("longPressPlaybackSpeed") private var holdSpeed = 2.0

    @AppStorage("overlayCastEnabled") private var airPlayButton = true
    @AppStorage("overlayCcEnabled") private var captionsButton = false
    @AppStorage("overlayPipEnabled") private var pipButton = false
    @AppStorage("overlayAutoplayEnabled") private var autoplayButton = false
    @AppStorage("overlaySleepTimerEnabled") private var sleepTimerButton = true
    @AppStorage("overlaySpeedIndicatorEnabled") private var speedIndicator = false
    @AppStorage("overlayCommentsEnabled") private var commentsButton = true

    var body: some View {
        Form {
            Section("Playback") {
                Toggle("Start videos paused", isOn: $startPaused)
                Toggle("Open videos in fullscreen", isOn: $openFullscreen)
                Toggle("Pause when muted", isOn: $pauseWhenMuted)
                    .help("Muting with the player's volume control pauses the video")
                Picker(selection: $rewind) {
                    Text("Off").tag(0)
                    ForEach(Array(stride(from: 5, through: 30, by: 5)), id: \.self) { Text("\($0) seconds").tag($0) }
                } label: {
                    Text("Rewind on resume")
                    Text("Jump back when a paused video plays again")
                }
                Picker(selection: $rewindPause) {
                    Text("Any pause").tag(0)
                    ForEach(Array(stride(from: 15, through: 300, by: 15)), id: \.self) { Text(Self.duration($0)).tag($0) }
                } label: {
                    Text("Minimum pause")
                    Text("Rewind only after a pause this long")
                }
                .disabled(rewind == 0)
                Picker("Autoplay delay", selection: $countdown) {
                    Text("None (switch immediately)").tag(0)
                    ForEach([3, 5, 10, 15, 20, 30], id: \.self) { Text("\($0) seconds").tag($0) }
                }
                .help("Count down before the next video starts")
                Toggle("Close app when the sleep timer ends", isOn: $sleepCloses)
            }

            Section("Seek bar") {
                Picker(selection: $previewStyle) {
                    Text("Filmstrip").tag("STRIP")
                    Text("Single frame").tag("FRAME")
                } label: {
                    Text("Scrub Preview")
                    Text("What the seekbar shows while you drag it")
                }
            }

            Section("Speed") {
                Toggle("Remember playback speed", isOn: $rememberSpeed)
                Toggle("Remember speed per channel", isOn: $speedPerChannel)
                Toggle("Speed slider", isOn: $speedSlider)
                Toggle("Custom speed presets", isOn: $customSpeeds)
                if customSpeeds {
                    TextField("Speeds", text: $customPresets, prompt: Text("0.8, 1, 1.3, 2"))
                        .help("Speeds from 0.1 to 10, separated by commas")
                }
                Picker("Hold to speed up", selection: $holdSpeed) {
                    Text("Off").tag(0.0)
                    ForEach([0.3, 0.5, 0.75, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0], id: \.self) {
                        Text("\($0.formatted())×").tag($0)
                    }
                }
                .help("The speed while you hold the mouse button on the video")
            }

            Section("Player buttons") {
                Toggle("AirPlay", isOn: $airPlayButton)
                Toggle("Captions", isOn: $captionsButton)
                Toggle("Picture in Picture", isOn: $pipButton)
                Toggle("Autoplay", isOn: $autoplayButton)
                Toggle("Sleep timer", isOn: $sleepTimerButton)
                Toggle("Speed indicator", isOn: $speedIndicator)
                Toggle("Comments", isOn: $commentsButton)
            }
        }
        .formStyle(.grouped)
    }

    private static func duration(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) seconds" }
        if seconds % 60 == 0 { return seconds == 60 ? "1 minute" : "\(seconds / 60) minutes" }
        return "\(seconds / 60) min \(seconds % 60) s"
    }
}
