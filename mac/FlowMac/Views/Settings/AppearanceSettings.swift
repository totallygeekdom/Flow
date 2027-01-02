import SwiftUI
import AppKit
import FlowCore

extension SettingsPage {
    static let appearance = SettingsPage(
        id: "appearance", title: "Appearance", symbol: "paintpalette",
        settings: [
            AppearanceSettings.playerAppearance, AppearanceSettings.sidebar, AppearanceSettings.appIcon, AppearanceSettings.homeViewMode, AppearanceSettings.cardsPerRow,
            AppearanceSettings.cardActions, AppearanceSettings.cardMarkWatched, AppearanceSettings.theme,
            AppearanceSettings.watchProgress, AppearanceSettings.dateTime, AppearanceSettings.palette, AppearanceSettings.libraryPreviews,
            AppearanceSettings.playlistCards, AppearanceSettings.notificationsButton,
            AppearanceSettings.profileButton, AppearanceSettings.settingsInProfileMenu,
        ]
    ) { AppearanceSettings() }
}

struct AppearanceSettings: View {
    static let playerAppearance = SettingInfo("Player Appearance", "Seek bar, ambient mode and mini player")
    static let sidebar = SettingInfo("Sidebar", "Which pages it lists, their order, and the one Flow opens on",
                                     keywords: ["tabs", "navigation", "order", "default", "explore", "downloads", "local media"])
    static let theme = SettingInfo("Theme", "Light, dark, or the same as your Mac", keywords: ["dark mode", "follow system"])
    static let appIcon = SettingInfo("App Icon", "The Dock icon while Flow Mac is open",
                                     keywords: ["launcher", "home screen icon", "logo", "dock"])
    static let watchProgress = SettingInfo("Show watch progress", "A bar on thumbnails for videos you've started")
    static let dateTime = SettingInfo("Date & Time Display", "Relative or exact upload dates")
    static let palette = SettingInfo("Palettes", "The accent colour of one of Flow's themes", keywords: ["theme", "colour", "color"])
    static let libraryPreviews = SettingInfo("Library previews", "Show a row of items under each Library section")
    static let playlistCards = SettingInfo("Playlist cards", "Show compact playlists as cards")
    static let notificationsButton = SettingInfo("Notifications button", "Show the bell in the top bar",
                                                 keywords: ["notifications", "bell", "inbox", "top bar", "hide"])
    static let profileButton = SettingInfo("Profile button", "Show your profile at the bottom of the sidebar",
                                           keywords: ["profile", "avatar", "switch user", "account"])
    static let settingsInProfileMenu = SettingInfo("Settings in profile menu", "Add Settings to the profile button's menu",
                                                   keywords: ["profile", "settings"])
    static let homeViewMode = SettingInfo("Home Display Mode", "Grid or list on Home")
    static let cardsPerRow = SettingInfo("Cards per row", "Auto fits the window. Pick a number to fix it.",
                                         keywords: ["columns", "grid", "layout"])
    static let cardActions = SettingInfo("Video card like & dislike buttons", "Like and dislike buttons on cards to tune your feed")
    static let cardMarkWatched = SettingInfo("Video card mark as watched button", "An eye button on cards to mark videos as watched")

    @State private var editingSidebar = false
    @AppStorage("appThemeMode") private var themeMode = "SYSTEM"
    @AppStorage("appPalette") private var palette = "SYSTEM"
    @AppStorage("showWatchProgress") private var showWatchProgress = true
    @AppStorage("homeViewMode") private var viewMode = "GRID"
    @AppStorage("homeFeedColumns") private var feedColumns = FeedColumns.auto.rawValue
    @AppStorage("videoCardActionsEnabled") private var cardActions = false
    @AppStorage("videoCardMarkWatchedEnabled") private var cardMarkWatched = false
    @AppStorage("libraryShelfPreviews") private var libraryPreviews = true
    @AppStorage("playlistCompactCards") private var playlistCards = false
    @AppStorage("showNotificationsInTopBar") private var notificationsButton = true
    @AppStorage("showProfileInTopBar") private var profileButton = true
    @AppStorage("settingsInProfileMenu") private var settingsInProfileMenu = false

    @AppStorage(AppIconChoice.key, store: .standard) private var appIcon = AppIconChoice.standard.id
    @State private var choosingIcon = false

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
                SettingPicker(Self.palette, selection: $palette) {
                    Text("System accent colour").tag("SYSTEM")
                    ForEach(ThemePalette.all) { Text($0.name).tag($0.id) }
                }
            }
            Section {
                LabeledContent {
                    Button(AppIconChoice.named(appIcon).name) { choosingIcon = true }
                } label: {
                    SettingLabel(Self.appIcon)
                }
                .id(Self.appIcon.title)
            }
            Section {
                SettingLink(Self.dateTime, page: SettingsPage.dateTime.id)
            }
            Section("Layout") {
                SettingPicker(Self.homeViewMode, selection: $viewMode) {
                    Text("Grid").tag("GRID")
                    Text("List").tag("LIST")
                }
                SettingToggle(Self.libraryPreviews, isOn: $libraryPreviews)
                SettingToggle(Self.playlistCards, isOn: $playlistCards)
                SettingToggle(Self.notificationsButton, isOn: $notificationsButton)
                SettingToggle(Self.profileButton, isOn: $profileButton)
                if profileButton { SettingToggle(Self.settingsInProfileMenu, isOn: $settingsInProfileMenu) }
                SettingPicker(Self.cardsPerRow, selection: $feedColumns) {
                    ForEach(FeedColumns.allCases, id: \.rawValue) { columns in
                        Text(columns.fixedCount.map(String.init) ?? "Auto").tag(columns.rawValue)
                    }
                }
            }
            Section("Sidebar") {
                LabeledContent {
                    Button("Choose…") { editingSidebar = true }
                } label: {
                    SettingLabel(Self.sidebar)
                }
                .id(Self.sidebar.title)
            }
            Section("Video cards") {
                SettingToggle(Self.cardActions, isOn: $cardActions)
                SettingToggle(Self.cardMarkWatched, isOn: $cardMarkWatched)
                SettingToggle(Self.watchProgress, isOn: $showWatchProgress)
            }
        }
        .sheet(isPresented: $choosingIcon) { AppIconSheet() }
        .sheet(isPresented: $editingSidebar) { SidebarSheet() }
    }
}

/// Settings' light or dark choice, for every window. The palette tints the window (see ThemePalettes).
@MainActor
enum AppTheme {
    /// The full screen video's window is dark whatever this says (`PlayerScreen`).
    static func apply() {
        NSApp.appearance = switch UserDefaults.profile.string(forKey: "appThemeMode") {
        case "LIGHT": NSAppearance(named: .aqua)
        case "DARK": NSAppearance(named: .darkAqua)
        default: nil
        }
    }
}
