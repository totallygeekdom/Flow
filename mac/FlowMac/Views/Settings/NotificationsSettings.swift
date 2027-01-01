import SwiftUI
import UserNotifications

extension SettingsPage {
    static let notifications = SettingsPage(
        id: "notifications", title: "Notifications", symbol: "bell",
        settings: [
            NotificationsSettings.enabled, NotificationsSettings.interval, NotificationsSettings.newVideos,
            NotificationsSettings.inbox, NotificationsSettings.shorts, NotificationsSettings.scheduled,
        ]
    ) { NotificationsSettings() }
}

/// Android's new-video notification settings, with its starting values.
struct NotificationsSettings: View {
    static let enabled = SettingInfo("Enable notifications", "Let Flow check for new videos while it is open")
    static let interval = SettingInfo("New Video Check Interval")
    static let newVideos = SettingInfo("New Videos", "Notify when subscribed channels upload new videos")
    static let inbox = SettingInfo("Inbox", "Mac notifications still follow each channel's bell.")
    static let scheduled = SettingInfo("Scheduled streams and premieres", "When off, you only get an alert when they start")
    static let shorts = SettingInfo("Shorts", "Include Shorts in new-video alerts from subscriptions")

    @AppStorage("notificationsEnabled") private var isEnabled = true
    @AppStorage("notifNewVideosEnabled") private var newVideosOn = true
    @AppStorage("notifShortsEnabled") private var shortsOn = true
    @AppStorage("notifScheduledEnabled") private var scheduledOn = true
    @AppStorage("inboxSource") private var inboxSource = "ALL"
    @AppStorage("subscriptionCheckIntervalMinutes") private var minutes = 360

    var body: some View {
        Form {
            Section("Feed Check Schedule") {
                SettingToggle(Self.enabled, isOn: $isEnabled)
                SettingPicker(Self.interval, selection: $minutes) {
                    Text("15 minutes").tag(15)
                    Text("30 minutes").tag(30)
                    Text("1 hour").tag(60)
                    Text("2 hours").tag(120)
                    Text("3 hours").tag(180)
                    Text("6 hours (default)").tag(360)
                    Text("12 hours").tag(720)
                    Text("24 hours").tag(1440)
                }
                .disabled(!isEnabled || !newVideosOn)
            }
            Section("Notification types") {
                SettingToggle(Self.newVideos, isOn: $newVideosOn)
                    .disabled(!isEnabled)
                SettingPicker(Self.inbox, selection: $inboxSource) {
                    Text("All subscriptions").tag("ALL")
                    Text("Channels with the bell on").tag("BELLED")
                }
                SettingToggle(Self.shorts, isOn: $shortsOn)
                    .disabled(!isEnabled || !newVideosOn)
                SettingToggle(Self.scheduled, isOn: $scheduledOn)
                    .disabled(!isEnabled || !newVideosOn)
            }
            Section {
                Button("System Notification Settings") {
                    let id = Bundle.main.bundleIdentifier ?? ""
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
        .onChange(of: isEnabled) { _, on in
            if on { Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) } }
        }
    }
}
