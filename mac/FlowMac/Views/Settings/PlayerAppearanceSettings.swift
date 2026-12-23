import SwiftUI

extension SettingsPage {
    static let playerAppearance = SettingsPage(
        id: "player_appearance", title: "Player Appearance", symbol: "play.rectangle", parent: "appearance",
        settings: [
            PlayerAppearanceSettings.frameStep, PlayerAppearanceSettings.miniPlayerSize,
            PlayerAppearanceSettings.miniPlayerSkip,
        ]
    ) { PlayerAppearanceSettings() }
}

struct PlayerAppearanceSettings: View {
    static let frameStep = SettingInfo("Frame Step Buttons", "Show step-back and step-forward arrows while paused")
    static let miniPlayerSize = SettingInfo("Mini Player Size")
    static let miniPlayerSkip = SettingInfo("Show Skip Buttons", "Show rewind and forward buttons on the mini player")

    @AppStorage("frameStepButtons") private var frameStepButtons = false
    @AppStorage("miniPlayerScale") private var miniPlayerScale = 0.45
    @AppStorage("miniPlayerShowSkipControls") private var miniPlayerShowSkipControls = false

    var body: some View {
        Form {
            Section("Seek bar") {
                SettingToggle(Self.frameStep, isOn: $frameStepButtons)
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
