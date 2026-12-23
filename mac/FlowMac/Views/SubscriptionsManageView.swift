import SwiftUI
import FlowCore
import UniformTypeIdentifiers

/// Android's Manage mode: search your channels, sort them, pin them and unsubscribe.
struct SubscriptionsManageView: View {
    let close: () -> Void

    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @State private var query = ""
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
        VStack(spacing: 0) {
            HStack {
                IconButton("Back", systemImage: "chevron.left", action: close)
                    .keyboardShortcut(.cancelAction)
                TextField("Search subscriptions ...", text: $query)
                    .textFieldStyle(.roundedBorder)
                Menu {
                    Picker("Sort channels", selection: Binding(
                        get: { state.sortMode },
                        set: { model.setSortMode($0) }
                    )) {
                        ForEach(Self.sortModes, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .menuStyle(.button)
                .fixedSize()
                .tooltip("Sort channels")
                IconButton("Import NewPipe Backup", systemImage: "square.and.arrow.down") { choosingFile = true }
                    .disabled(isImporting)
            }
            .padding()

            if let importStatus {
                HStack(spacing: 8) {
                    if isImporting { ProgressView().controlSize(.small) }
                    Text(importStatus).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if !isImporting {
                        IconButton("Dismiss", systemImage: "xmark") { self.importStatus = nil }
                            .buttonStyle(.borderless)
                    }
                }
                .padding(.horizontal)
                .padding(.bottom, 6)
            }

            List {
                if !pinned.isEmpty {
                    Section("Pinned") {
                        ForEach(pinned) { row($0) }
                            .onMove { from, to in
                                var ids = pinned.map(\.id)
                                ids.move(fromOffsets: from, toOffset: to)
                                model.setPinnedOrder(ids)
                            }
                    }
                }
                Section(filtered.count == 1 ? "1 channel" : "\(filtered.count) channels") {
                    ForEach(filtered) { row($0) }
                    if filtered.isEmpty {
                        Text("No subscriptions found")
                            .foregroundStyle(.secondary)
                    }
                }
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

    private func row(_ item: SubscriptionsModel.ChannelItem) -> some View {
        HStack(spacing: 14) {
            Button {
                appState.path.append(item.channel)
            } label: {
                HStack(spacing: 14) {
                    ChannelAvatar(channel: item.channel, size: 40)
                    Text(item.channel.name)
                        .font(.headline)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .clickable()

            Menu {
                actions(item)
            } label: {
                Text("Subscribed")
            }
            .fixedSize()
        }
        .padding(.vertical, 4)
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
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .padding()
    }
}
