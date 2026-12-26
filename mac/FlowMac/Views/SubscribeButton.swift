import SwiftUI
import FlowCore

/// Subscribe, or once subscribed Android's bell button: click it to turn the channel's
/// notifications on or off, or open its menu.
struct SubscribeButton: View {
    let channel: Channel
    @Environment(LibraryModel.self) private var library
    @Environment(NotificationsModel.self) private var notifications
    @AppStorage("notesEnabled") private var personalNotes = true
    @AppStorage("channelNotesEnabled") private var channelNotes = true
    @State private var editingNote = false
    @State private var groupChannelId: String?

    var body: some View {
        if library.isSubscribed(channel.id) {
            let belled = notifications.belled.contains(channel.id)
            // One capsule: the bell, then the menu. (A menu with a main action came out flat grey.)
            HStack(spacing: 0) {
                Button {
                    notifications.setBell(channel.id, !belled)
                } label: {
                    Label("Subscribed", systemImage: belled ? "bell.badge.fill" : "bell.slash")
                        .labelStyle(.titleAndIcon)
                        .pillLabel()
                }
                .hoverHelp(belled ? "Turn off notifications for \(channel.name)" : "Turn on notifications for \(channel.name)")
                Divider().frame(height: 16)
                Menu {
                    ChannelAlertItems(channelId: channel.id)
                    Divider()
                    // Android's note and group entries, on every subscribe button.
                    if personalNotes && channelNotes {
                        Button(library.data.channelNotes[channel.id] == nil ? "Add Note" : "Edit Note") { editingNote = true }
                    }
                    ChannelGroupMenu(channelId: channel.id) { groupChannelId = channel.id }
                    Divider()
                    Button("Unsubscribe", role: .destructive) { library.toggleSubscription(channel) }
                } label: {
                    Image(systemName: "chevron.down").pillLabel()
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .hoverHelp("Notifications and more for \(channel.name)")
                .accessibilityLabel("Notifications and more for \(channel.name)")
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            .fixedSize()
            .clickable()
            .sheet(isPresented: $editingNote) { ChannelNoteSheet(channel: channel) }
            .newGroupPrompt(for: $groupChannelId, model: library.subscriptions)
        } else {
            Button {
                library.toggleSubscription(channel)
            } label: {
                Label("Subscribe", systemImage: "plus")
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
            .clickable()
            .tint(.red)
            .hoverHelp("Subscribe to \(channel.name)")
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
