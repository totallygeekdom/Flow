import SwiftUI
import FlowCore

extension SettingsPage {
    static let history = SettingsPage(
        id: "history", title: "History & privacy", symbol: "clock.arrow.circlepath",
        settings: [
            HistorySettings.pauseWatchHistory, HistorySettings.save, HistorySettings.suggestions,
            HistorySettings.maxSize, HistorySettings.autoDelete, HistorySettings.retention, HistorySettings.clear,
        ]
    ) { HistorySettings() }
}

/// Android's "History & privacy": whether watches and searches are kept, and for how long.
struct HistorySettings: View {
    static let pauseWatchHistory = SettingInfo("Pause watch history",
                                               "Stop saving what you watch. Deep Flow also pauses learning")
    static let save = SettingInfo("Save Search History", "Save your searches for quick access")
    static let suggestions = SettingInfo("Search Suggestions", "Show suggestions while typing")
    static let maxSize = SettingInfo("Max History Size", "Choose how many searches to keep", keywords: ["search history"])
    static let autoDelete = SettingInfo("Auto-Delete History", "Delete old searches automatically")
    static let retention = SettingInfo("Retention Period", "Delete searches older than this", keywords: ["search history"])
    static let clear = SettingInfo("Clear Search History", "Remove all search queries", keywords: ["delete"])

    @AppStorage("watchHistoryPaused") private var watchHistoryPaused = false
    @AppStorage("searchHistoryEnabled") private var savesSearches = true
    @AppStorage("searchSuggestionsEnabled") private var showsSuggestions = true
    @AppStorage("searchHistoryMaxSize") private var size = 50
    @AppStorage("searchHistoryAutoDelete") private var deletesOld = false
    @AppStorage("searchHistoryRetentionDays") private var retentionDays = 90
    @AppStorage("searchHistory") private var searches = ""
    @State private var confirmingClear = false

    private static let sizes = [25, 50, 100, 200, 500]
    private static let periods = [(7, "1 week"), (30, "1 month"), (90, "3 months"), (180, "6 months"), (365, "1 year")]

    var body: some View {
        Form {
            Section("Watch history") {
                SettingToggle(Self.pauseWatchHistory, isOn: $watchHistoryPaused)
            }
            Section("Search History") {
                SettingToggle(Self.save, isOn: $savesSearches)
                    .onChange(of: savesSearches) { if !savesSearches { Recap.searchHistoryCleared() } }
                SettingToggle(Self.suggestions, isOn: $showsSuggestions)
                SettingPicker(Self.maxSize, selection: $size) {
                    ForEach(Self.sizes, id: \.self) { Text("\($0) searches").tag($0) }
                }
                .disabled(!savesSearches)
            }
            Section("Auto-Delete History") {
                SettingToggle(Self.autoDelete, isOn: $deletesOld)
                if deletesOld {
                    SettingPicker(Self.retention, selection: $retentionDays) {
                        ForEach(Self.periods, id: \.0) { Text($0.1).tag($0.0) }
                    }
                }
                Button("Clear Search History…", role: .destructive) { confirmingClear = true }
                    .id(Self.clear.title)
            }
        }
        .confirmationDialog("Clear Search History?", isPresented: $confirmingClear) {
            Button("Clear", role: .destructive) {
                searches = ""
                Recap.searchHistoryCleared()
            }
        } message: {
            Text("Permanently delete all search history.")
        }
    }
}
