import SwiftUI
import FlowCore

extension SettingsPage {
    static let language = SettingsPage(
        id: "language", title: "Language & region", symbol: "globe",
        settings: [LanguageSettings.contentLanguage, LanguageSettings.originalTitles, LanguageSettings.translateWith,
                   LanguageSettings.translateInto]
    ) { LanguageSettings() }
}

/// Android's "Language & region". The content country is "Content region" in Feeds & content, and
/// the app itself is only in English.
struct LanguageSettings: View {
    static let contentLanguage = SettingInfo("Content language", "Language of titles, trending and recommendations")
    static let originalTitles = SettingInfo("Original titles", "Show titles in the video's own language")

    static let translateWith = SettingInfo("Translate with", "Comments and descriptions",
                                           keywords: ["translation", "libretranslate", "lingva", "server"])
    static let translateInto = SettingInfo("Translate into", keywords: ["translation language"])

    @AppStorage("translation_use_server", store: .standard) private var useServer = false
    @AppStorage("translation_server_type", store: .standard) private var serverType = "libretranslate"
    @AppStorage("translation_server_url", store: .standard) private var serverURL = ""
    @AppStorage("translation_api_key", store: .standard) private var apiKey = ""
    @AppStorage("translation_target", store: .standard) private var target = ""
    @AppStorage("contentLanguage", store: .standard) private var language = "app"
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
            translation
        }
    }

    private var translation: some View {
        Section("Translation") {
            SettingPicker(Self.translateWith, selection: $useServer) {
                Text("Apple Translation").tag(false)
                Text("Your own server").tag(true)
            }
            if useServer {
                Picker("Server type", selection: $serverType) {
                    Text("LibreTranslate").tag("libretranslate")
                    Text("Lingva").tag("lingva")
                }
                TextField("Server address", text: $serverURL, prompt: Text("translate.example.com"))
                if !serverURL.isEmpty && !Translator.isValidAddress(serverURL) {
                    Text("Use https, or http only for a server on your own network.").foregroundStyle(.red)
                }
                if serverType == "libretranslate" {
                    SecureField("API key (optional)", text: $apiKey)
                }
                SettingPicker(Self.translateInto, selection: $target) {
                    Text("Follow content language").tag("")
                    ForEach(Language.contentLanguages, id: \.tag) { Text($0.name).tag($0.tag) }
                }
            }
        }
    }
}
