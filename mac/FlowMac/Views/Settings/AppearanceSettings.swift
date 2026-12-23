import SwiftUI
import FlowCore

extension SettingsPage {
    static let appearance = SettingsPage(
        id: "appearance", title: "Appearance", symbol: "paintpalette",
        settings: [
            AppearanceSettings.playerAppearance, AppearanceSettings.homeViewMode, AppearanceSettings.cardsPerRow,
            AppearanceSettings.cardActions, AppearanceSettings.cardMarkWatched,
        ]
    ) { AppearanceSettings() }
}

struct AppearanceSettings: View {
    static let playerAppearance = SettingInfo("Player Appearance", "Seek bar, ambient mode and mini player")
    static let homeViewMode = SettingInfo("Home Display Mode", "Grid or list on Home")
    static let cardsPerRow = SettingInfo("Cards per row", "Auto fits the window. Pick a number to fix it.",
                                         keywords: ["columns", "grid", "layout"])
    static let cardActions = SettingInfo("Video card like & dislike buttons", "Like and dislike buttons on cards to tune your feed")
    static let cardMarkWatched = SettingInfo("Video card mark as watched button", "An eye button on cards to mark videos as watched")

    @AppStorage("homeViewMode") private var viewMode = "GRID"
    @AppStorage("homeFeedColumns") private var feedColumns = FeedColumns.auto.rawValue
    @AppStorage("videoCardActionsEnabled") private var cardActions = false
    @AppStorage("videoCardMarkWatchedEnabled") private var cardMarkWatched = false

    var body: some View {
        Form {
            Section {
                SettingLink(Self.playerAppearance, page: SettingsPage.playerAppearance.id)
            }
            Section("Layout") {
                SettingPicker(Self.homeViewMode, selection: $viewMode) {
                    Text("Grid").tag("GRID")
                    Text("List").tag("LIST")
                }
                SettingPicker(Self.cardsPerRow, selection: $feedColumns) {
                    ForEach(FeedColumns.allCases, id: \.rawValue) { columns in
                        Text(columns.fixedCount.map(String.init) ?? "Auto").tag(columns.rawValue)
                    }
                }
            }
            Section("Video cards") {
                SettingToggle(Self.cardActions, isOn: $cardActions)
                SettingToggle(Self.cardMarkWatched, isOn: $cardMarkWatched)
            }
        }
    }
}
