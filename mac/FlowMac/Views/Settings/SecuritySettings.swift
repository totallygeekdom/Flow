import SwiftUI

extension SettingsPage {
    static let security = SettingsPage(
        id: "security", title: "Security", symbol: "lock",
        settings: [SecuritySettings.appLock, SecuritySettings.lockAfter]
    ) { SecuritySettings() }
}

/// Android's "Security". "Hide in recent apps" isn't here: macOS has no way to blank an app's
/// window in Mission Control.
struct SecuritySettings: View {
    static let appLock = SettingInfo("App lock", "Ask for your Mac's unlock to open Flow", keywords: ["touch id", "password"])
    static let lockAfter = SettingInfo("Lock after", "How long Flow can be off the screen before it asks again")

    @AppStorage("app_lock_enabled", store: .standard) private var enabled = false
    @AppStorage("app_lock_delay_minutes", store: .standard) private var delay = 0

    /// Turning it on or off asks for the unlock first, as on Android.
    private var guarded: Binding<Bool> {
        Binding(get: { enabled }, set: { wanted in
            Task {
                if await AppLock.shared.authenticate(wanted ? "turn on App lock" : "turn off App lock") {
                    enabled = wanted
                }
            }
        })
    }

    var body: some View {
        Form {
            Section {
                SettingToggle(Self.appLock, isOn: guarded)
                if enabled {
                    SettingPicker(Self.lockAfter, selection: $delay) {
                        Text("Immediately").tag(0)
                        Text("1 minute").tag(1)
                        Text("5 minutes").tag(5)
                        Text("15 minutes").tag(15)
                    }
                }
            } footer: {
                Text("Flow counts as off the screen when it's hidden or minimised, the screen sleeps or the Mac locks. Sound and picture-in-picture keep playing while it's locked.")
            }
        }
    }
}
