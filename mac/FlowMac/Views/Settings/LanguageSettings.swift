import SwiftUI
import FlowCore

extension SettingsPage {
    static let language = SettingsPage(
        id: "language", title: "Language & region", symbol: "globe",
        settings: [LanguageSettings.contentLanguage, LanguageSettings.originalTitles]
    ) { LanguageSettings() }
}

/// Android's "Language & region". The content country is "Content region" in Feeds & content, and
/// the app itself is only in English.
struct LanguageSettings: View {
    static let contentLanguage = SettingInfo("Content language", "Language of titles, trending and recommendations")
    static let originalTitles = SettingInfo("Original titles", "Show titles in the video's own language")

    @AppStorage("contentLanguage") private var language = "app"
    @AppStorage("originalTitles") private var original = false
    @Environment(LibraryModel.self) private var library

    var body: some View {
        Form {
            SettingPicker(Self.contentLanguage, selection: $language) {
                Text("Follow app language").tag("app")
                ForEach(Language.contentLanguages, id: \.tag) { Text($0.name).tag($0.tag) }
            }
            .onChange(of: language) {
                Language.apply()
                library.home.refresh()
            }
            SettingToggle(Self.originalTitles, isOn: $original)
        }
    }
}
