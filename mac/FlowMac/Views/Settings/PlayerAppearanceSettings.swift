import SwiftUI

extension SettingsPage {
    static let playerAppearance = SettingsPage(
        id: "player_appearance", title: "Player Appearance", symbol: "play.rectangle", parent: "appearance",
        settings: [
            PlayerAppearanceSettings.scrubPreview, PlayerAppearanceSettings.frameStep,
            PlayerAppearanceSettings.ambientMode, PlayerAppearanceSettings.ambientGlow,
            PlayerAppearanceSettings.ambientMotion, PlayerAppearanceSettings.paidPromotion,
            PlayerAppearanceSettings.miniPlayerSize,
            PlayerAppearanceSettings.miniPlayerSkip,
        ]
    ) { PlayerAppearanceSettings() }
}

struct PlayerAppearanceSettings: View {
    static let scrubPreview = SettingInfo("Scrub Preview", "What the seekbar shows while you drag it")
    static let ambientMode = SettingInfo("Ambient mode", "Fills black bars with the video's colors")
    static let ambientGlow = SettingInfo("Ambient glow", "The video's colors glow around the player")
    static let ambientMotion = SettingInfo("Ambient motion", "How quickly the colors follow the video")
    static let paidPromotion = SettingInfo("Show paid promotion label", "Say when a creator declared paid promotion")
    static let frameStep = SettingInfo("Frame Step Buttons", "Show step-back and step-forward arrows while paused")
    static let idleProgress = SettingInfo("Progress Bar While Controls Are Hidden", "A thin line along the bottom of the video")
    static let zoomToFill = SettingInfo("Zoom to Fill Screen", "Full screen starts zoomed, cropping any black bars")
    static let miniPlayerSize = SettingInfo("Mini Player Size")
    static let miniPlayerSkip = SettingInfo("Show Skip Buttons", "Show rewind and forward buttons on the mini player")

    @AppStorage("scrubPreviewStyle") private var previewStyle = "STRIP"
    @AppStorage("videoAmbientModeEnabled") private var ambientModeEnabled = false
    @AppStorage("videoAmbientGlowEnabled") private var ambientGlowEnabled = false
    @AppStorage("videoAmbientResponsive") private var ambientResponsive = false
    @AppStorage("paidPromotionLabel") private var paidPromotionLabel = false
    @AppStorage("frameStepButtons", store: .standard) private var frameStepButtons = false
    @AppStorage("portraitIdleProgressBar", store: .standard) private var idleProgressBar = "ON_VIDEO"
    @AppStorage("fullscreenZoomToFill", store: .standard) private var zoomToFill = false
    @AppStorage("miniPlayerScale") private var miniPlayerScale = 0.45
    @AppStorage("miniPlayerShowSkipControls") private var miniPlayerShowSkipControls = false

    var body: some View {
        Form {
            Section("Video player") {
                SettingToggle(Self.ambientMode, isOn: $ambientModeEnabled)
                SettingToggle(Self.ambientGlow, isOn: $ambientGlowEnabled)
                SettingPicker(Self.ambientMotion, selection: $ambientResponsive) {
                    Text("Smooth").tag(false)
                    Text("Responsive").tag(true)
                }
                .disabled(!ambientModeEnabled && !ambientGlowEnabled)
                SettingToggle(Self.paidPromotion, isOn: $paidPromotionLabel)
            }
            Section("Seek bar") {
                SettingPicker(Self.scrubPreview, selection: $previewStyle) {
                    Text("Filmstrip").tag("STRIP")
                    Text("Single frame").tag("FRAME")
                }
                SettingToggle(Self.frameStep, isOn: $frameStepButtons)
                SettingPicker(Self.idleProgress, selection: $idleProgressBar) {
                    Text("On the video").tag("ON_VIDEO")
                    Text("Below the video").tag("BELOW_VIDEO")
                    Text("Off").tag("OFF")
                }
                SettingToggle(Self.zoomToFill, isOn: $zoomToFill)
            }
            Section("Mini player") {
                SettingPicker(Self.miniPlayerSize, selection: $miniPlayerScale) {
                    Text("Small").tag(0.35)
                    Text("Normal").tag(0.45)
                    Text("Large").tag(0.55)
                }
                SettingToggle(Self.miniPlayerSkip, isOn: $miniPlayerShowSkipControls)
            }
        }
    }
}
