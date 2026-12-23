import SwiftUI

extension SettingsPage {
    static let wellbeing = SettingsPage(
        id: "wellbeing", title: "Wellbeing", symbol: "figure.mind.and.body",
        settings: [WellbeingSettings.breakReminder, WellbeingSettings.breakFrequency]
    ) { WellbeingSettings() }
}

struct WellbeingSettings: View {
    static let breakReminder = SettingInfo("Break Reminder", "Take regular breaks while watching")
    static let breakFrequency = SettingInfo("Break frequency")

    @AppStorage("breakReminder") private var reminder = false
    @AppStorage("breakFrequency") private var frequency = 30

    var body: some View {
        Form {
            SettingToggle(Self.breakReminder, isOn: $reminder)
            SettingPicker(Self.breakFrequency, selection: $frequency) {
                ForEach([5, 10, 15, 20, 30, 45, 60, 90, 120], id: \.self) { Text("Every \($0) minutes").tag($0) }
            }
            .disabled(!reminder)
        }
    }
}
