import AppKit
import SwiftUI
import FlowCore

/// Subscribe, or once subscribed Android's bell button: click it to turn the channel's
/// notifications on or off, or open its menu.
struct SubscribeButton: View {
    /// Android's shapes: the usual one; without the word "Subscribed", for little room; and the
    /// square of its Simple Shorts player, a plus or a tick.
    enum Form { case full, bell, square }

    let channel: Channel
    var form = Form.full
    /// The square's fill before subscribing.
    var tint = Color.accentColor
    @Environment(LibraryModel.self) private var library
    @Environment(NotificationsModel.self) private var notifications
    @AppStorage("notesEnabled") private var personalNotes = true
    @AppStorage("channelNotesEnabled") private var channelNotes = true
    @State private var editingNote = false
    @State private var groupChannelId: String?

    var body: some View {
        if form == .square {
            square
        } else if library.isSubscribed(channel.id) {
            let belled = notifications.belled.contains(channel.id)
            // One capsule: the bell, then the menu. (A menu with a main action came out flat grey.)
            HStack(spacing: 0) {
                Button {
                    notifications.setBell(channel.id, !belled)
                } label: {
                    if form == .bell {
                        Image(systemName: belled ? "bell.badge.fill" : "bell.slash").pillLabel()
                    } else {
                        Label("Subscribed", systemImage: belled ? "bell.badge.fill" : "bell.slash")
                            .labelStyle(.titleAndIcon)
                            .pillLabel()
                    }
                }
                .accessibilityLabel("Notifications")
                .hoverHelp(belled ? "Turn off notifications for \(channel.name)" : "Turn on notifications for \(channel.name)")
                Divider().frame(height: 16)
                Button(action: showMenu) {
                    Image(systemName: "chevron.down").pillLabel()
                }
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
            .hoverHelp("Subscribe to \(channel.name)")
        }
    }

    /// A click subscribes or unsubscribes at once and says which, as on Android. Android has no
    /// bell here; a right click has it.
    private var square: some View {
        let subscribed = library.isSubscribed(channel.id)
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return Button {
            library.toggleSubscription(channel)
            library.announce(subscribed ? "Unsubscribed from \(channel.name)" : "Subscribed to \(channel.name)")
        } label: {
            Image(systemName: subscribed ? "checkmark" : "plus")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(subscribed ? Color.clear : tint, in: shape)
                .overlay { if subscribed { shape.strokeBorder(.white, lineWidth: 1) } }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .clickable()
        .hoverHelp(subscribed ? "Unsubscribe from \(channel.name)" : "Subscribe to \(channel.name)")
        .accessibilityLabel(subscribed ? "Unsubscribe" : "Subscribe")
        .contextMenu {
            if subscribed { ChannelAlertItems(channelId: channel.id) }
        }
    }

    /// The bell, Android's note and group entries, and Unsubscribe. An AppKit menu made once, as
    /// it's opened: a SwiftUI `Menu` is rebuilt whenever its page redraws, which drops the pointer's
    /// highlight and the submenu being opened (Shorts redraw while they play).
    private func showMenu() {
        let menu = NSMenu()
        let id = channel.id
        let belled = notifications.belled.contains(id)
        menu.addItem(ActionItem("Notifications", on: belled) { notifications.setBell(id, !belled) })
        let defaults = UserDefaults.profile
        // What the bell covers beside normal uploads.
        if belled {
            // Nothing to choose while Shorts alerts are off everywhere.
            if defaults.object(forKey: "notifShortsEnabled") as? Bool ?? true {
                let muted = NotificationsModel.isMuted(id, NotificationsModel.mutedShortsKey)
                menu.addItem(ActionItem("Shorts alerts", on: !muted) {
                    notifications.setMuted(id, NotificationsModel.mutedShortsKey, !muted)
                })
            }
            let muted = NotificationsModel.isMuted(id, NotificationsModel.mutedLiveKey)
            menu.addItem(ActionItem("Live stream alerts", on: !muted) {
                notifications.setMuted(id, NotificationsModel.mutedLiveKey, !muted)
            })
        }
        if UserDefaults.standard.bool(forKey: "channelAutoDownloadEnabled") {
            var channels = Set(defaults.stringArray(forKey: "autoDownloadChannels") ?? [])
            let on = channels.contains(id)
            menu.addItem(ActionItem("Download new uploads", on: on) {
                if on { channels.remove(id) } else { channels.insert(id) }
                defaults.set(channels.sorted(), forKey: "autoDownloadChannels")
            })
        }
        menu.addItem(.separator())
        if personalNotes && channelNotes {
            menu.addItem(ActionItem(library.data.channelNotes[id] == nil ? "Add Note" : "Edit Note") { editingNote = true })
        }
        let groups = NSMenu()
        for group in library.subscriptions.state.groups where !group.isUngrouped {
            let member = group.channelIds.contains(id)
            groups.addItem(ActionItem(group.name, on: member) {
                let others = group.channelIds.filter { $0 != id }
                library.subscriptions.updateGroup(group.name, name: group.name,
                                                  channelIds: member ? others : others + [id],
                                                  inAll: group.isInAll)
            })
        }
        groups.addItem(.separator())
        groups.addItem(ActionItem("New Group…") { groupChannelId = id })
        let addToGroup = NSMenuItem(title: "Add to group", action: nil, keyEquivalent: "")
        addToGroup.submenu = groups
        if UserDefaults.standard.object(forKey: "subsGroupsEnabled") as? Bool ?? true { menu.addItem(addToGroup) }
        menu.addItem(.separator())
        menu.addItem(ActionItem("Unsubscribe") { library.toggleSubscription(channel) })
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
    }
}

/// The menu rows for a subscribed channel's bell and, when channel downloads are on, its
/// automatic downloads.
struct ChannelAlertItems: View {
    let channelId: String
    @Environment(NotificationsModel.self) private var notifications
    @AppStorage("channelAutoDownloadEnabled", store: .standard) private var autoDownloads = false
    @AppStorage("notifShortsEnabled") private var shortsAlerts = true

    private func coverage(_ title: String, _ key: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { !NotificationsModel.isMuted(channelId, key) },
            set: { notifications.setMuted(channelId, key, !$0) }
        ))
    }

    var body: some View {
        Toggle("Notifications", isOn: Binding(
            get: { notifications.belled.contains(channelId) },
            set: { notifications.setBell(channelId, $0) }
        ))
        if notifications.belled.contains(channelId) {
            if shortsAlerts { coverage("Shorts alerts", NotificationsModel.mutedShortsKey) }
            coverage("Live stream alerts", NotificationsModel.mutedLiveKey)
        }
        if autoDownloads {
            Toggle("Download new uploads", isOn: Binding(
                get: { (UserDefaults.profile.stringArray(forKey: "autoDownloadChannels") ?? []).contains(channelId) },
                set: { on in
                    var channels = Set(UserDefaults.profile.stringArray(forKey: "autoDownloadChannels") ?? [])
                    if on { channels.insert(channelId) } else { channels.remove(channelId) }
                    UserDefaults.profile.set(channels.sorted(), forKey: "autoDownloadChannels")
                }
            ))
        }
    }
}

/// A menu row that runs a closure.
private final class ActionItem: NSMenuItem {
    private let run: () -> Void

    init(_ title: String, on: Bool = false, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
        state = on ? .on : .off
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { run() }
}
