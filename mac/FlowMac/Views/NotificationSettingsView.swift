import SwiftUI
import UserNotifications

/// Settings > Notifications: Android's new-video settings, with its starting values.
struct NotificationSettingsView: View {
    @AppStorage("notificationsEnabled") private var enabled = true
    @AppStorage("notifNewVideosEnabled") private var newVideos = true
    @AppStorage("notifShortsEnabled") private var shorts = true
    @AppStorage("inboxSource") private var inboxSource = "ALL"
    @AppStorage("subscriptionCheckIntervalMinutes") private var interval = 360

    var body: some View {
        Form {
            Section("Feed Check Schedule") {
                Toggle(isOn: $enabled) {
                    Text("Enable notifications")
                    Text("Let Flow check for new videos while it is open")
                }
                Picker("New Video Check Interval", selection: $interval) {
                    Text("15 minutes").tag(15)
                    Text("30 minutes").tag(30)
                    Text("1 hour").tag(60)
                    Text("2 hours").tag(120)
                    Text("3 hours").tag(180)
                    Text("6 hours (default)").tag(360)
                    Text("12 hours").tag(720)
                    Text("24 hours").tag(1440)
                }
                .disabled(!enabled || !newVideos)
            }
            Section("Notification types") {
                Toggle(isOn: $newVideos) {
                    Text("New Videos")
                    Text("Notify when subscribed channels upload new videos")
                }
                .disabled(!enabled)
                Picker(selection: $inboxSource) {
                    Text("All subscriptions").tag("ALL")
                    Text("Channels with the bell on").tag("BELLED")
                } label: {
                    Text("Inbox")
                    Text("Mac notifications still follow each channel's bell.")
                }
                Toggle(isOn: $shorts) {
                    Text("Shorts")
                    Text("Include Shorts in new-video alerts from subscriptions")
                }
                .disabled(!enabled || !newVideos)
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
        .formStyle(.grouped)
        .onChange(of: enabled) { _, on in
            if on { Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) } }
        }
    }
}
