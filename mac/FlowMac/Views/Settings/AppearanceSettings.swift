import SwiftUI
import AppKit
import FlowCore

extension SettingsPage {
    static let appearance = SettingsPage(
        id: "appearance", title: "Appearance", symbol: "paintpalette",
        settings: [
            AppearanceSettings.playerAppearance, AppearanceSettings.homeViewMode, AppearanceSettings.cardsPerRow,
            AppearanceSettings.cardActions, AppearanceSettings.cardMarkWatched, AppearanceSettings.theme,
            AppearanceSettings.watchProgress, AppearanceSettings.dateTime,
        ]
    ) { AppearanceSettings() }
}

struct AppearanceSettings: View {
    static let playerAppearance = SettingInfo("Player Appearance", "Seek bar, ambient mode and mini player")
    static let theme = SettingInfo("Theme", "Light, dark, or the same as your Mac", keywords: ["dark mode", "follow system"])
    static let watchProgress = SettingInfo("Show watch progress", "A bar on thumbnails for videos you've started")
    static let dateTime = SettingInfo("Date & Time Display", "Relative or exact upload dates")
    static let homeViewMode = SettingInfo("Home Display Mode", "Grid or list on Home")
    static let cardsPerRow = SettingInfo("Cards per row", "Auto fits the window. Pick a number to fix it.",
                                         keywords: ["columns", "grid", "layout"])
    static let cardActions = SettingInfo("Video card like & dislike buttons", "Like and dislike buttons on cards to tune your feed")
    static let cardMarkWatched = SettingInfo("Video card mark as watched button", "An eye button on cards to mark videos as watched")

    @AppStorage("appThemeMode") private var themeMode = "SYSTEM"
    @AppStorage("showWatchProgress") private var showWatchProgress = true
    @AppStorage("homeViewMode") private var viewMode = "GRID"
    @AppStorage("homeFeedColumns") private var feedColumns = FeedColumns.auto.rawValue
    @AppStorage("videoCardActionsEnabled") private var cardActions = false
    @AppStorage("videoCardMarkWatchedEnabled") private var cardMarkWatched = false

    var body: some View {
        Form {
            Section {
                SettingLink(Self.playerAppearance, page: SettingsPage.playerAppearance.id)
            }
            Section("Theme") {
                SettingPicker(Self.theme, selection: $themeMode) {
                    Text("Follow system").tag("SYSTEM")
                    Text("Light").tag("LIGHT")
                    Text("Dark").tag("DARK")
                }
                .onChange(of: themeMode) { AppTheme.apply() }
            }
            Section {
                SettingLink(Self.dateTime, page: SettingsPage.dateTime.id)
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
                SettingToggle(Self.watchProgress, isOn: $showWatchProgress)
            }
        }
    }
}

/// Settings' light or dark choice, for every window. Android's colour themes aren't ported.
@MainActor
enum AppTheme {
    static func apply() {
        NSApp.appearance = switch UserDefaults.standard.string(forKey: "appThemeMode") {
        case "LIGHT": NSAppearance(named: .aqua)
        case "DARK": NSAppearance(named: .darkAqua)
        default: nil
        }
    }
}
