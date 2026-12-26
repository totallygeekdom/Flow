import SwiftUI
import FlowCore
import UniformTypeIdentifiers

/// Android's Manage mode: search your channels, sort them, pin them and unsubscribe.
struct SubscriptionsManageView: View {
    @Environment(\.coveringTitle) private var covering
    /// Typed in the title bar's search field.
    @Binding var query: String
    let close: () -> Void

    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @State private var unsubscribed: Channel?
    @State private var newGroupChannel: String?
    @State private var notedChannel: Channel?
    @AppStorage("channelNotesEnabled") private var channelNotesSetting = true
    @AppStorage("notesEnabled") private var personalNotes = true
    private var channelNotesEnabled: Bool { personalNotes && channelNotesSetting }
    @State private var choosingFile = false
    /// What the NewPipe import is doing, or how it ended.
    @State private var importStatus: String?
    @State private var isImporting = false

    private static let sortModes = [
        ("DEFAULT", "Default"), ("NAME_ASC", "Name (A–Z)"),
        ("RECENTLY_UPDATED", "Recently updated"), ("MOST_WATCHED", "Most watched"),
    ]

    private var model: SubscriptionsModel { library.subscriptions }
    private var state: SubscriptionsModel.State { library.subscriptions.state }

    private var filtered: [SubscriptionsModel.ChannelItem] {
        query.trimmingCharacters(in: .whitespaces).isEmpty
            ? state.channels
            : state.channels.filter { $0.channel.name.localizedCaseInsensitiveContains(query) }
    }

    /// Pinned channels in pin order; hidden while searching, as on Android.
    private var pinned: [SubscriptionsModel.ChannelItem] {
        query.isEmpty ? Array(state.quickAccess.prefix(state.pinnedCount)) : []
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)], alignment: .leading, spacing: 12) {
                if !pinned.isEmpty {
                    Section {
                        ForEach(pinned) { item in
                            card(item)
                                .draggable(item.id)
                                .dropDestination(for: String.self) { ids, _ in movePinned(ids.first, to: item.id) }
                        }
                    } header: {
                        heading("Pinned")
                    }
                }
                Section {
                    ForEach(filtered) { card($0) }
                } header: {
                    if !pinned.isEmpty { heading("All channels") }
                }
            }
            .padding()
        }
        .overlay {
            if filtered.isEmpty {
                ContentUnavailableView("No subscriptions found", systemImage: "magnifyingglass")
            }
        }
        .topBar {
            if let importStatus { importBar(importStatus) }
        }
        .navigationSubtitle(covering != nil ? "" : filtered.count == 1 ? "1 channel" : "\(filtered.count) channels")
        .pageToolbar {
            ToolbarItem(placement: .navigation) {
                IconButton("Back", systemImage: "chevron.left", shortcut: "Esc", action: close)
                    .keyboardShortcut(.cancelAction)
            }
            ToolbarItemGroup {
                Menu {
                    Picker("Sort channels", selection: Binding(
                        get: { state.sortMode },
                        set: { model.setSortMode($0) }
                    )) {
                        ForEach(Self.sortModes, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Sort channels", systemImage: "arrow.up.arrow.down")
                }
                .hoverHelp("Sort channels")
                IconButton("Import NewPipe Backup", systemImage: "square.and.arrow.down") { choosingFile = true }
                    .disabled(isImporting)
            }
        }
        .overlay(alignment: .bottom) {
            if let channel = unsubscribed { undoBanner(channel) }
        }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { Task { await importNewPipe(url) } }
        }
        .sheet(item: $notedChannel) { ChannelNoteSheet(channel: $0) }
        .newGroupPrompt(for: $newGroupChannel, model: library.subscriptions)
        .task(id: unsubscribed) {
            guard unsubscribed != nil else { return }
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { unsubscribed = nil }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
    }

    private func importBar(_ status: String) -> some View {
        HStack(spacing: 8) {
            if isImporting { ProgressView().controlSize(.small) }
            Text(status).foregroundStyle(.secondary)
            if !isImporting {
                IconButton("Dismiss", systemImage: "xmark") { importStatus = nil }
                    .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .glassEffect()
        .padding(.vertical, 8)
    }

    /// Dragging a pinned channel onto another puts it in that one's place.
    private func movePinned(_ dragged: String?, to target: String) -> Bool {
        var ids = pinned.map(\.id)
        guard let dragged, let from = ids.firstIndex(of: dragged), let to = ids.firstIndex(of: target), from != to else { return false }
        ids.move(fromOffsets: [from], toOffset: to > from ? to + 1 : to)
        model.setPinnedOrder(ids)
        return true
    }

    private func importNewPipe(_ url: URL) async {
        isImporting = true
        importStatus = "Importing subscriptions from NewPipe backup..."
        defer { isImporting = false }
        do {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let json = try String(contentsOf: url, encoding: .utf8)
            let channels = try await model.readNewPipeExport(json) { done, total in
                Task { @MainActor in
                    // A late update mustn't replace the result.
                    if isImporting { importStatus = "Importing subscriptions from NewPipe backup... \(done) of \(total)" }
                }
            }
            let added = library.addSubscriptions(channels)
            importStatus = "Imported \(channels.count) NewPipe \(channels.count == 1 ? "subscription" : "subscriptions"), \(added) new"
        } catch {
            importStatus = "Failed to import NewPipe backup: \(error.localizedDescription)"
        }
    }

    /// A soft card rather than glass: there can be hundreds, and they have to scroll smoothly.
    private func card(_ item: SubscriptionsModel.ChannelItem) -> some View {
        HStack(spacing: 12) {
            Button {
                appState.path.append(item.channel)
            } label: {
                HStack(spacing: 12) {
                    ChannelAvatar(channel: item.channel, size: 44)
                    Text(item.channel.name)
                        .font(.headline)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .clickable()

            Menu("Subscribed") {
                actions(item)
            }
            .menuStyle(.borderlessButton)
            .foregroundStyle(.secondary)
            .fixedSize()
            .hoverHelp("Options for \(item.channel.name)")
        }
        .padding(12)
        .panelSurface()
        .contextMenu { actions(item) }
    }

    @ViewBuilder
    private func actions(_ item: SubscriptionsModel.ChannelItem) -> some View {
        Button(item.isPinned ? "Unpin" : "Pin to start") { model.togglePin(item.id) }
        Toggle("Hide Shorts from this channel", isOn: Binding(
            get: { item.hidesShorts },
            set: { library.setShortsHidden($0, for: item.channel) }
        ))
        if channelNotesEnabled {
            Button(library.data.channelNotes[item.id] == nil ? "Add note" : "Edit note") { notedChannel = item.channel }
        }
        ChannelGroupMenu(channelId: item.id) { newGroupChannel = item.id }
        ChannelAlertItems(channelId: item.id)
        Divider()
        Button("Unsubscribe", role: .destructive) {
            // The stored channel keeps its picture for Undo.
            let channel = library.data.subscriptions.first { $0.id == item.id } ?? item.channel
            library.toggleSubscription(channel)
            unsubscribed = channel
        }
    }

    private func undoBanner(_ channel: Channel) -> some View {
        HStack(spacing: 16) {
            Text("Unsubscribed from \(channel.name)")
            Button("Undo") {
                if !library.isSubscribed(channel.id) { library.toggleSubscription(channel) }
                unsubscribed = nil
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .glassEffect()
        .padding()
    }
}
