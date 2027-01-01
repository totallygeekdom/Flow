import SwiftUI

extension SettingsPage {
    static let dateTime = SettingsPage(
        id: "datetime", title: "Date & Time Display", symbol: "calendar",
        settings: [
            DateTimeSettings.mode, DateTimeSettings.format, DateTimeSettings.lists,
            DateTimeSettings.watch, DateTimeSettings.description,
        ]
    ) { DateTimeSettings() }
}

/// Android's "Date & Time Display": how upload dates read, with a preview.
struct DateTimeSettings: View {
    static let mode = SettingInfo("Time display", keywords: ["date", "relative", "ago"])
    static let format = SettingInfo("Exact date format", keywords: ["ISO"])
    static let lists = SettingInfo("Lists & cards", keywords: ["date"])
    static let watch = SettingInfo("Watch page", keywords: ["date"])
    static let description = SettingInfo("Description", keywords: ["date"])

    @AppStorage("dateDisplayMode") private var displayMode = "RELATIVE"
    @AppStorage("dateFormatStyle") private var formatStyle = DateFormatChoice.system.rawValue
    @AppStorage("dateModeLists") private var listsMode = "DEFAULT"
    @AppStorage("dateModeWatch") private var watchMode = "DEFAULT"
    @AppStorage("dateModeDescription") private var descriptionMode = "DEFAULT"

    /// Android's preview is an upload 215 days old.
    private let sample = Date(timeIntervalSinceNow: -215 * 86_400)

    var body: some View {
        Form {
            Section("Preview") {
                LabeledContent("Lists & cards", value: preview(listsMode))
                LabeledContent("Watch page", value: preview(watchMode))
                LabeledContent("Description", value: preview(descriptionMode))
            }
            Section {
                SettingPicker(Self.mode, selection: $displayMode) {
                    Text("Relative time (e.g. 7 months ago)").tag("RELATIVE")
                    Text("Exact date").tag("EXACT")
                    Text("Both").tag("BOTH")
                }
                SettingPicker(Self.format, selection: $formatStyle) {
                    ForEach(DateFormatChoice.allCases, id: \.rawValue) { style in
                        Text(style == .system ? "System default" : style.format(sample)).tag(style.rawValue)
                    }
                }
            }
            Section {
                override(Self.lists, $listsMode)
                override(Self.watch, $watchMode)
                override(Self.description, $descriptionMode)
            } header: {
                Text("Per-section overrides")
            } footer: {
                Text("Change the format for specific places. Default follows the setting above.")
            }
        }
    }

    private func override(_ info: SettingInfo, _ selection: Binding<String>) -> some View {
        SettingPicker(info, selection: selection) {
            Text("Default").tag("DEFAULT")
            Text("Relative").tag("RELATIVE")
            Text("Exact").tag("EXACT")
            Text("Both").tag("BOTH")
        }
    }

    private func preview(_ override: String) -> String {
        let exact = (DateFormatChoice(rawValue: formatStyle) ?? .system).format(sample)
        switch override == "DEFAULT" ? displayMode : override {
        case "EXACT": return exact
        case "BOTH": return "7 months ago • \(exact)"
        default: return "7 months ago"
        }
    }
}
