import SwiftUI

extension SettingsPage {
    static let integrations = SettingsPage(
        id: "integrations", title: "Integrations", symbol: "puzzlepiece.extension",
        settings: [
            IntegrationsSettings.sponsorBlock, IntegrationsSettings.deArrow,
            IntegrationsSettings.deArrowThumbnailsOnly, IntegrationsSettings.dislikes,
        ]
    ) { IntegrationsSettings() }
}

struct IntegrationsSettings: View {
    static let sponsorBlock = SettingInfo("SponsorBlock", "Skip sponsored segments")
    static let deArrow = SettingInfo("DeArrow", "Swap clickbait titles and thumbnails for community ones")
    static let deArrowThumbnailsOnly = SettingInfo("DeArrow thumbnails only", "Never show the uploader's thumbnail")
    static let dislikes = SettingInfo("Return YouTube Dislike", "Show dislike counts from Return YouTube Dislike")

    @AppStorage("sponsorBlockEnabled") private var sponsorBlockEnabled = true
    @AppStorage("dearrowEnabled") private var dearrowEnabled = false
    @AppStorage("dearrowThumbnailsOnly") private var dearrowThumbnailsOnly = false
    @AppStorage("returnYouTubeDislike") private var returnYouTubeDislike = true

    var body: some View {
        Form {
            Section {
                SettingToggle(Self.sponsorBlock, isOn: $sponsorBlockEnabled)
            }
            Section {
                SettingToggle(Self.deArrow, isOn: $dearrowEnabled)
                SettingToggle(Self.deArrowThumbnailsOnly, isOn: $dearrowThumbnailsOnly)
                    .disabled(!dearrowEnabled)
            }
            Section {
                SettingToggle(Self.dislikes, isOn: $returnYouTubeDislike)
            }
        }
    }
}
