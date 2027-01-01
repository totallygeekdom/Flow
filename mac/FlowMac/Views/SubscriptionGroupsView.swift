import SwiftUI
import FlowCore

/// Android's Manage Groups: reorder, hide, edit, delete and create the groups that filter the feed.
struct SubscriptionGroupsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryModel.self) private var library
    @State private var isEditing = false
    /// The group being edited; nil while creating one.
    @State private var edited: SubscriptionsModel.Group?

    private var model: SubscriptionsModel { library.subscriptions }
    private var groups: [SubscriptionsModel.Group] { library.subscriptions.state.groups }

    var body: some View {
        if isEditing {
            GroupEditorView(existing: edited, close: { dismiss() })
        } else {
            manager
        }
    }

    private var manager: some View {
        VStack(spacing: 0) {
            Text("Manage Groups")
                .font(.title3.bold())
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            if groups.isEmpty {
                Text("No groups yet. Create one to filter your feed.")
                    .foregroundStyle(.secondary)
                    .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(groups) { row($0) }
                        .onMove { from, to in
                            var names = groups.map(\.name)
                            names.move(fromOffsets: from, toOffset: to)
                            model.setGroupOrder(names)
                        }
                }
            }
            HStack {
                Button {
                    edited = nil
                    isEditing = true
                } label: {
                    Label("New Group", systemImage: "plus")
                }
                Spacer()
                Button("Close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding()
        }
        .frame(width: 460, height: 420)
    }

    private func row(_ group: SubscriptionsModel.Group) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text(group.isUngrouped ? "Ungrouped" : group.name)
                .lineLimit(1)
                .opacity(group.isHidden ? 0.5 : 1)
            Spacer()
            Text(group.channelIds.count == 1 ? "1 channel" : "\(group.channelIds.count) channels")
                .font(.caption)
                .foregroundStyle(.secondary)
                .opacity(group.isHidden ? 0.5 : 1)
            if !group.isUngrouped {
                IconButton(group.isHidden ? "Show group" : "Hide group", systemImage: group.isHidden ? "eye.slash" : "eye") {
                    model.setGroupHidden(group.name, !group.isHidden)
                }
                IconButton("Edit Group", systemImage: "pencil") {
                    edited = group
                    isEditing = true
                }
                IconButton("Delete", systemImage: "trash") {
                    model.deleteGroup(group.name)
                }
                .foregroundStyle(.red)
            }
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 4)
        .accessibilityAction(named: "Move up") { move(group, by: -1) }
        .accessibilityAction(named: "Move down") { move(group, by: 1) }
    }

    private func move(_ group: SubscriptionsModel.Group, by offset: Int) {
        var names = groups.map(\.name)
        guard let index = names.firstIndex(of: group.name), names.indices.contains(index + offset) else { return }
        names.swapAt(index, index + offset)
        model.setGroupOrder(names)
    }
}

private struct GroupEditorView: View {
    let existing: SubscriptionsModel.Group?
    let close: () -> Void

    @Environment(LibraryModel.self) private var library
    @State private var name = ""
    @State private var inAll = true
    @State private var selected: Set<String> = []
    @State private var query = ""

    private var isHidden: Bool { existing?.isHidden ?? false }

    /// The saved members first, so a row stays put when it is ticked.
    private var channels: [Channel] {
        let members = Set(existing?.channelIds ?? [])
        let all = library.data.subscriptions
        let ordered = all.filter { members.contains($0.id) } + all.filter { !members.contains($0.id) }
        return query.trimmingCharacters(in: .whitespaces).isEmpty
            ? ordered
            : ordered.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(existing == nil ? "New Group" : "Edit Group")
                .font(.title3.bold())
            TextField("Group name", text: $name)
                .textFieldStyle(.roundedBorder)
            Toggle(isOn: Binding(get: { inAll && !isHidden }, set: { inAll = $0 })) {
                Text("Show in All")
                if isHidden {
                    Text("Hidden groups stay out of All").font(.caption).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .disabled(isHidden)
            TextField("Search channels…", text: $query)
                .textFieldStyle(.roundedBorder)
            List(channels) { channel in
                Toggle(isOn: Binding(
                    get: { selected.contains(channel.id) },
                    set: { if $0 { selected.insert(channel.id) } else { selected.remove(channel.id) } }
                )) {
                    HStack(spacing: 8) {
                        ChannelAvatar(channel: channel, size: 28)
                        Text(channel.name).lineLimit(1)
                    }
                }
                .toggleStyle(.checkbox)
            }
            HStack {
                Spacer()
                Button("Cancel", action: close)
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    let trimmed = name.trimmingCharacters(in: .whitespaces)
                    if let existing {
                        library.subscriptions.updateGroup(existing.name, name: trimmed, channelIds: Array(selected), inAll: inAll)
                    } else {
                        library.subscriptions.createGroup(trimmed, channelIds: Array(selected), inAll: inAll)
                    }
                    close()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || selected.isEmpty)
            }
        }
        .padding()
        .frame(width: 460, height: 520)
        .onAppear {
            name = existing?.name ?? ""
            inAll = existing?.isInAll ?? true
            selected = Set(existing?.channelIds ?? [])
        }
    }
}

/// "Add to group" in a channel's menu: tick the groups it belongs to, or start a new one with it.
struct ChannelGroupMenu: View {
    let channelId: String
    /// Menus can't show a text field, so the page asks for the new group's name.
    let newGroup: () -> Void

    @AppStorage("subsGroupsEnabled") private var groupsEnabled = true
    @Environment(LibraryModel.self) private var library

    var body: some View {
        if groupsEnabled { menu }
    }

    private var menu: some View {
        Menu("Add to group") {
            ForEach(library.subscriptions.state.groups.filter { !$0.isUngrouped }) { group in
                Toggle(group.name, isOn: Binding(
                    get: { group.channelIds.contains(channelId) },
                    set: { isMember in
                        let others = group.channelIds.filter { $0 != channelId }
                        library.subscriptions.updateGroup(group.name, name: group.name,
                                                          channelIds: isMember ? others + [channelId] : others,
                                                          inAll: group.isInAll)
                    }
                ))
            }
            Divider()
            Button("New Group…", action: newGroup)
        }
    }
}

extension View {
    /// Asks for a name and starts a group holding `channelId`; does nothing while it is nil.
    func newGroupPrompt(for channelId: Binding<String?>, model: SubscriptionsModel) -> some View {
        modifier(NewGroupPrompt(channelId: channelId, model: model))
    }
}

private struct NewGroupPrompt: ViewModifier {
    @Binding var channelId: String?
    let model: SubscriptionsModel
    @State private var name = ""

    func body(content: Content) -> some View {
        content.alert("New Group", isPresented: Binding(get: { channelId != nil }, set: { if !$0 { channelId = nil } })) {
            TextField("Group name", text: $name)
            Button("Save") {
                let trimmed = name.trimmingCharacters(in: .whitespaces)
                if let channelId, !trimmed.isEmpty, !model.state.groups.contains(where: { $0.name == trimmed }) {
                    model.createGroup(trimmed, channelIds: [channelId], inAll: true)
                }
                name = ""
                channelId = nil
            }
            Button("Cancel", role: .cancel) {
                name = ""
                channelId = nil
            }
        }
    }
}

/// Android's "Show group on channel avatars" (off to start): the first group holding the channel.
struct ChannelGroupBadge: View {
    let channelId: String

    @AppStorage("showChannelGroupBadges") private var isShown = false
    @AppStorage("subsGroupsEnabled") private var groupsEnabled = true
    @Environment(LibraryModel.self) private var library

    var body: some View {
        if isShown, groupsEnabled, let group = library.subscriptions.state.groups.first(where: { !$0.isUngrouped && $0.channelIds.contains(channelId) }) {
            Text(group.name)
                .font(.system(size: 9, weight: .medium))
                .fixedSize()
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .glassEffect()
                .allowsHitTesting(false)
        }
    }
}
