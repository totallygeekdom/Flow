import SwiftUI

extension SettingsPage {
    static let quality = SettingsPage(
        id: "quality", title: "Quality", symbol: "4k.tv",
        settings: [QualitySettings.video, QualitySettings.shorts]
    ) { QualitySettings() }
}

struct QualitySettings: View {
    static let video = SettingInfo("Video quality", keywords: ["resolution", "1080p", "preferred quality"])
    static let shorts = SettingInfo("Shorts quality", keywords: ["resolution"])

    @Environment(PlayerController.self) private var player

    var body: some View {
        @Bindable var player = player
        Form {
            Section("Video") {
                SettingPicker(Self.video, selection: $player.maxHeight) { options }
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
