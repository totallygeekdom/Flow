import SwiftUI

extension SettingsPage {
    static let integrations = SettingsPage(
        id: "integrations", title: "Integrations", symbol: "puzzlepiece.extension",
        settings: [
            IntegrationsSettings.sponsorBlock, IntegrationsSettings.startOff, IntegrationsSettings.skipNotice,
            IntegrationsSettings.skipButtonStyle, IntegrationsSettings.segments, IntegrationsSettings.submit, IntegrationsSettings.deArrow,
            IntegrationsSettings.deArrowRandomFrame,
            IntegrationsSettings.deArrowThumbnailsOnly, IntegrationsSettings.deArrowBadge, IntegrationsSettings.dislikes,
        ]
    ) { IntegrationsSettings() }
}

struct IntegrationsSettings: View {
    static let sponsorBlock = SettingInfo("SponsorBlock", "Skip sponsored segments")
    static let startOff = SettingInfo("Start videos with it off", "Turn it on for a video from the player", keywords: ["SponsorBlock"])
    static let skipNotice = SettingInfo("Show skip message", "Shows a message when a segment is skipped", keywords: ["SponsorBlock"])
    static let submit = SettingInfo("Submit Segments", "Show a button in the player to submit new segments", keywords: ["SponsorBlock"])
    static let skipButtonStyle = SettingInfo("Skip button style", keywords: ["SponsorBlock"])
    static let segments = SettingInfo("SponsorBlock Segment Actions", "What happens for each kind of segment",
                                      keywords: ["colors", "categories"])
    static let deArrow = SettingInfo("DeArrow", "Swap clickbait titles and thumbnails for community ones")
    static let deArrowThumbnailsOnly = SettingInfo("DeArrow thumbnails only", "Never show the uploader's thumbnail")
    static let deArrowRandomFrame = SettingInfo("Use a video frame", "When nothing is submitted, show a frame from the video", keywords: ["DeArrow"])
    static let deArrowBadge = SettingInfo("Show DeArrow Badge", "Display a badge on thumbnails corrected by DeArrow", keywords: ["DeArrow"])
    static let dislikes = SettingInfo("Return YouTube Dislike", "Show dislike counts from Return YouTube Dislike")

    @Environment(PlayerController.self) private var player
    @AppStorage("sponsorBlockEnabled") private var sponsorBlockEnabled = false
    @AppStorage("sbStartOff") private var sponsorBlockStartOff = false
    @AppStorage("sbSubmitEnabled") private var sponsorBlockSubmit = false
    @AppStorage("sbSkipNotice") private var sponsorBlockNotice = true
    @AppStorage("sbSkipButtonStyle") private var sponsorBlockButtonStyle = "FULL"
    @AppStorage("dearrowEnabled") private var dearrowEnabled = false
    @AppStorage("dearrowRandomFrame") private var dearrowRandomFrame = true
    @AppStorage("dearrowThumbnailsOnly") private var dearrowThumbnailsOnly = false
    @AppStorage("dearrowBadge") private var dearrowBadge = false
    @AppStorage("returnYouTubeDislike") private var returnYouTubeDislike = true

    var body: some View {
        Form {
            Section {
                SettingToggle(Self.sponsorBlock, isOn: $sponsorBlockEnabled)
                Group {
                    SettingToggle(Self.startOff, isOn: $sponsorBlockStartOff)
                    SettingToggle(Self.skipNotice, isOn: $sponsorBlockNotice)
                    SettingToggle(Self.submit, isOn: $sponsorBlockSubmit)
                    SettingPicker(Self.skipButtonStyle, selection: $sponsorBlockButtonStyle) {
                        Text("Full (names the segment)").tag("FULL")
                        Text("Compact (just Skip)").tag("COMPACT")
                        Text("Icon only").tag("ICON_ONLY")
                    }
                    SettingLink(Self.segments, page: SettingsPage.sponsorBlockSegments.id)
                }
                .disabled(!sponsorBlockEnabled)
            }
            Section {
                SettingToggle(Self.deArrow, isOn: $dearrowEnabled)
                // "Thumbnails only" needs the random frame, so it shows as on and locked, as on Android.
                SettingToggle(Self.deArrowRandomFrame, isOn: Binding(
                    get: { dearrowRandomFrame || dearrowThumbnailsOnly }, set: { dearrowRandomFrame = $0 }))
                    .disabled(!dearrowEnabled || dearrowThumbnailsOnly)
                SettingToggle(Self.deArrowThumbnailsOnly, isOn: $dearrowThumbnailsOnly)
                    .disabled(!dearrowEnabled)
                SettingToggle(Self.deArrowBadge, isOn: $dearrowBadge)
                    .disabled(!dearrowEnabled)
            }
            Section {
                SettingToggle(Self.dislikes, isOn: $returnYouTubeDislike)
            }
        }
        .onChange(of: sponsorBlockEnabled) { player.applySponsorBlockSettings() }
        .onChange(of: sponsorBlockStartOff) { player.applySponsorBlockSettings() }
    }
}
