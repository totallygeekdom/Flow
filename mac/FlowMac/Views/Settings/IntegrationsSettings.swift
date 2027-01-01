import SwiftUI

extension SettingsPage {
    static let integrations = SettingsPage(
        id: "integrations", title: "Integrations", symbol: "puzzlepiece.extension",
        settings: [
            IntegrationsSettings.sponsorBlock, IntegrationsSettings.startOff, IntegrationsSettings.skipNotice,
            IntegrationsSettings.skipButtonStyle, IntegrationsSettings.segments, IntegrationsSettings.submit, IntegrationsSettings.userID, IntegrationsSettings.deArrow,
            IntegrationsSettings.deArrowRandomFrame,
            IntegrationsSettings.deArrowThumbnailsOnly, IntegrationsSettings.deArrowBadge, IntegrationsSettings.dislikes,
            IntegrationsSettings.aiBlock, IntegrationsSettings.aiWarn, IntegrationsSettings.aiHidden,
            IntegrationsSettings.aiSource, IntegrationsSettings.aiAttribution,
            IntegrationsSettings.aiReport, IntegrationsSettings.aiReportName,
        ]
    ) { IntegrationsSettings() }
}

struct IntegrationsSettings: View {
    static let sponsorBlock = SettingInfo("SponsorBlock", "Skip sponsored segments")
    static let startOff = SettingInfo("Start videos with it off", "Turn it on for a video from the player", keywords: ["SponsorBlock"])
    static let skipNotice = SettingInfo("Show skip message", "Shows a message when a segment is skipped", keywords: ["SponsorBlock"])
    static let submit = SettingInfo("Submit Segments", "Show a button in the player to submit new segments", keywords: ["SponsorBlock"])
    static let userID = SettingInfo("SponsorBlock User ID", "Your private ID for submitting segments. Leave empty for a new one.",
                                    keywords: ["SponsorBlock"])
    static let skipButtonStyle = SettingInfo("Skip button style", keywords: ["SponsorBlock"])
    static let segments = SettingInfo("SponsorBlock Segment Actions", "What happens for each kind of segment",
                                      keywords: ["colors", "categories"])
    static let deArrow = SettingInfo("DeArrow", "Swap clickbait titles and thumbnails for community ones")
    static let deArrowThumbnailsOnly = SettingInfo("DeArrow thumbnails only", "Never show the uploader's thumbnail")
    static let deArrowRandomFrame = SettingInfo("Use a video frame", "When nothing is submitted, show a frame from the video", keywords: ["DeArrow"])
    static let deArrowBadge = SettingInfo("Show DeArrow Badge", "Display a badge on thumbnails corrected by DeArrow", keywords: ["DeArrow"])
    static let dislikes = SettingInfo("Return YouTube Dislike", "Show dislike counts from Return YouTube Dislike")
    static let aiBlock = SettingInfo("Hide AI channels", "Uses the community list AiSList", keywords: ["AI content"])
    static let aiWarn = SettingInfo("Label suspected AI channels", "Marks their videos instead of hiding them",
                                    keywords: ["AI content", "AiSList"])
    static let aiHidden = SettingInfo("Hidden for you", "How many AI channels were hidden", keywords: ["AI content"])
    static let aiSource = SettingInfo("List source", keywords: ["AiSList", "server", "AI content"])
    static let aiAttribution = SettingInfo("List by AiSList", "CC BY-NC 4.0")
    static let aiReport = SettingInfo("Report from the video menu", "Adds Report AI channel to video menus and the video page",
                                      keywords: ["AiSList", "Report AI channels"])
    static let aiReportName = SettingInfo("Submitter name", "AiSList shows this name next to your reports on its public leaderboard",
                                          keywords: ["AiSList", "Report AI channels"])

    @Environment(PlayerController.self) private var player
    @AppStorage("sponsorBlockEnabled") private var sponsorBlockEnabled = false
    @AppStorage("sbStartOff") private var sponsorBlockStartOff = false
    @AppStorage("sbSubmitEnabled") private var sponsorBlockSubmit = false
    @AppStorage("sbUserId") private var sponsorBlockUserID = ""
    @AppStorage("sbSkipNotice") private var sponsorBlockNotice = true
    @AppStorage("sbSkipButtonStyle") private var sponsorBlockButtonStyle = "FULL"
    @AppStorage("dearrowEnabled") private var dearrowEnabled = false
    @AppStorage("dearrowRandomFrame") private var dearrowRandomFrame = true
    @AppStorage("dearrowThumbnailsOnly") private var dearrowThumbnailsOnly = false
    @AppStorage("dearrowBadge") private var dearrowBadge = false
    @AppStorage("returnYouTubeDislike") private var returnYouTubeDislike = true

    @AppStorage("aiListReportEnabled") private var aiReport = false
    @AppStorage("aiListReportName") private var aiReportName = ""

    var body: some View {
        Form {
            Section {
                SettingToggle(Self.sponsorBlock, isOn: $sponsorBlockEnabled)
                Group {
                    SettingToggle(Self.startOff, isOn: $sponsorBlockStartOff)
                    SettingToggle(Self.skipNotice, isOn: $sponsorBlockNotice)
                    SettingToggle(Self.submit, isOn: $sponsorBlockSubmit)
                    TextField(text: $sponsorBlockUserID, prompt: Text("Made when you first submit")) { SettingLabel(Self.userID) }
                        .id(Self.userID.title)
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
            AiListSection()
            Section {
                SettingToggle(Self.aiReport, isOn: $aiReport)
                TextField(text: $aiReportName, prompt: Text("Not set")) { SettingLabel(Self.aiReportName) }
                    .disabled(!aiReport)
            } header: {
                Text("Report AI channels")
            } footer: {
                Text("A report sends the channel, the video and your submitter name to AiSList. Their reviewers check it before the channel is added.")
            }
        }
        .onChange(of: sponsorBlockEnabled) { player.applySponsorBlockSettings() }
        .onChange(of: sponsorBlockStartOff) { player.applySponsorBlockSettings() }
    }
}
