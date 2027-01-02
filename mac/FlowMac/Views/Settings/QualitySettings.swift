import SwiftUI

extension SettingsPage {
    static let quality = SettingsPage(
        id: "quality", title: "Quality", symbol: "4k.tv",
        settings: [QualitySettings.video, QualitySettings.remember, QualitySettings.lowerWhenSmall, QualitySettings.shorts]
    ) { QualitySettings() }
}

struct QualitySettings: View {
    static let video = SettingInfo("Video quality", keywords: ["resolution", "1080p", "preferred quality"])
    static let remember = SettingInfo("Remember Quality", "The next video starts at the quality you last picked in the player")
    static let lowerWhenSmall = SettingInfo("Lower Quality When Small", "Auto uses up to 480p while the video is small")
    static let shorts = SettingInfo("Shorts quality", keywords: ["resolution"])

    @Environment(PlayerController.self) private var player
    @AppStorage("rememberVideoQuality", store: .standard) private var rememberQuality = false
    @AppStorage("lowerQualityWhenSmall", store: .standard) private var lowerWhenSmall = true

    var body: some View {
        @Bindable var player = player
        Form {
            Section("Video") {
                SettingPicker(Self.video, selection: $player.defaultMaxHeight) {
                    Text("Auto").tag(0)
                    options
                }
                SettingToggle(Self.remember, isOn: $rememberQuality)
                SettingToggle(Self.lowerWhenSmall, isOn: $lowerWhenSmall)
            }
            Section("Shorts") {
                SettingPicker(Self.shorts, selection: $player.shortsMaxHeight) { options }
            }
        }
    }

    private var options: some View {
        ForEach(PlayerController.qualityOptions, id: \.self) { Text(verbatim: "\($0)p").tag($0) }
    }
}
