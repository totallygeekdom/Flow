import SwiftUI
import FlowCore

/// Subscribe, or once subscribed Android's bell button: click it to turn the channel's
/// notifications on or off, or open its menu.
struct SubscribeButton: View {
    let channel: Channel
    @Environment(LibraryModel.self) private var library
    @Environment(NotificationsModel.self) private var notifications

    var body: some View {
        if library.isSubscribed(channel.id) {
            let belled = notifications.belled.contains(channel.id)
            Menu {
                ChannelAlertItems(channelId: channel.id)
                Divider()
                Button("Unsubscribe", role: .destructive) { library.toggleSubscription(channel) }
            } label: {
                Label("Subscribed", systemImage: belled ? "bell.badge.fill" : "bell.slash")
                    .labelStyle(.titleAndIcon)
            } primaryAction: {
                notifications.setBell(channel.id, !belled)
            }
            .fixedSize()
            .help(belled ? "Turn off notifications for \(channel.name)" : "Turn on notifications for \(channel.name)")
        } else {
            Button {
                library.toggleSubscription(channel)
            } label: {
                Label("Subscribe", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .clickable()
            .tint(.red)
            .help("Subscribe to \(channel.name)")
        }
    }
}

/// The menu rows for a subscribed channel's bell and, when channel downloads are on, its
/// automatic downloads.
struct ChannelAlertItems: View {
    let channelId: String
    @Environment(NotificationsModel.self) private var notifications
    @AppStorage("channelAutoDownloadEnabled") private var autoDownloads = false

    var body: some View {
        Toggle("Notifications", isOn: Binding(
            get: { notifications.belled.contains(channelId) },
            set: { notifications.setBell(channelId, $0) }
        ))
        if autoDownloads {
            Toggle("Download new uploads", isOn: Binding(
                get: { (UserDefaults.standard.stringArray(forKey: "autoDownloadChannels") ?? []).contains(channelId) },
                set: { on in
                    var channels = Set(UserDefaults.standard.stringArray(forKey: "autoDownloadChannels") ?? [])
                    if on { channels.insert(channelId) } else { channels.remove(channelId) }
                    UserDefaults.standard.set(channels.sorted(), forKey: "autoDownloadChannels")
                }
            ))
        }
    }
}
