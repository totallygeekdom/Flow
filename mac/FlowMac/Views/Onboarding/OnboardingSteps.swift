import FlowCore
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

struct OnboardingInterests: View {
    @Binding var topics: [String]
    private let catalog = SharedRecommendations.topicCatalog

    var body: some View {
        Form {
            ForEach(catalog, id: \.name) { category in
                Section(category.name) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), alignment: .leading)], alignment: .leading, spacing: 8) {
                        ForEach(category.topics, id: \.self) { topic in
                            Toggle(topic, isOn: Binding(
                                get: { topics.contains(topic) },
                                set: { on in
                                    topics.removeAll { $0 == topic }
                                    if on { topics.append(topic) }
                                }
                            ))
                            .toggleStyle(.button)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// A list of channels to offer before anything is typed.
struct ChannelSuggestions {
    let title: String
    let footer: String
    let channels: [Channel]
}

struct OnboardingChannels: View {
    /// The first few picked topics are offered as searches, as on Android.
    let topics: [String]
    @Binding var added: [Channel]
    @Binding var belled: Set<String>
    /// Settings > Your taste > Discover channels lists these; setup has none.
    var suggestions: [ChannelSuggestions] = []

    @Environment(LibraryModel.self) private var library
    @Environment(NotificationsModel.self) private var notifications
    @State private var query = ""
    @State private var results: [Channel] = []
    @State private var isSearching = false
    @State private var failed = false

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("Search channels", text: $query, prompt: Text("Search channels…"))
                        .labelsHidden()
                    if isSearching { ProgressView().controlSize(.small) }
                }
                if !topics.isEmpty {
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(topics.prefix(6), id: \.self) { topic in
                                Button(topic) { query = topic }
                            }
                        }
                        .buttonBorderShape(.capsule)
                    }
                    .scrollIndicators(.never)
                    // Discover channels widens the page's side margins, which mustn't reach this row.
                    .contentMargins(.horizontal, 0, for: .scrollContent)
                }
            }
            if query.isEmpty {
                ForEach(suggestions, id: \.title) { group in
                    Section {
                        ForEach(group.channels) { row($0) }
                    } header: {
                        Text(group.title)
                    } footer: {
                        Text(group.footer)
                    }
                }
            }
            Section {
                if query.isEmpty {
                    Text("Type a channel name to search").foregroundStyle(.secondary)
                } else if failed {
                    Text("The search failed. Check your connection and type again.").foregroundStyle(.secondary)
                } else if results.isEmpty, !isSearching {
                    Text("No channels found for \"\(query)\"").foregroundStyle(.secondary)
                } else {
                    ForEach(results) { row($0) }
                }
            } footer: {
                if !added.isEmpty {
                    Text("\(added.count) channel\(added.count == 1 ? "" : "s") added")
                }
            }
        }
        .formStyle(.grouped)
        // Restarting the task on each keystroke is what waits for you to stop typing.
        .task(id: query) { await search() }
    }

    private func row(_ channel: Channel) -> some View {
        let subscribed = library.isSubscribed(channel.id)
        let picture = channel.thumbnailURL ?? ChannelAvatarStore.shared.url(for: channel.id)
        return HStack {
            AsyncImage(url: picture) { $0.resizable().scaledToFill() } placeholder: { Color.secondary.opacity(0.2) }
                .frame(width: 36, height: 36)
                .clipShape(Circle())
                // Suggestions come from this Mac's own memory, which keeps no pictures.
                .task(id: channel.id) {
                    guard channel.thumbnailURL == nil else { return }
                    await ChannelAvatarStore.shared.load(channelId: channel.id, name: channel.name,
                                                         subscriptions: library.data.subscriptions)
                }
            VStack(alignment: .leading) {
                Text(channel.name).lineLimit(1)
                if let subscribers = channel.subscriberText {
                    Text(subscribers).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if subscribed {
                let on = belled.contains(channel.id)
                Button { setBell(channel.id, !on) } label: { Image(systemName: on ? "bell.fill" : "bell") }
                    .buttonStyle(.borderless)
                    .hoverHelp(on ? "Stop new-video alerts from this channel" : "Get new-video alerts from this channel")
                    .accessibilityLabel(on ? "Turn off alerts" : "Turn on alerts")
            }
            Button(subscribed ? "Subscribed" : "Subscribe") { toggle(channel) }
        }
    }

    private func toggle(_ channel: Channel) {
        library.toggleSubscription(channel)
        added.removeAll { $0.id == channel.id }
        if library.isSubscribed(channel.id) {
            added.append(channel)
        } else {
            belled.remove(channel.id)
        }
    }

    private func setBell(_ id: String, _ on: Bool) {
        if on { belled.insert(id) } else { belled.remove(id) }
        notifications.setBell(id, on)
    }

    private func search() async {
        failed = false
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else {
            results = []
            isSearching = false
            return
        }
        try? await Task.sleep(for: .milliseconds(400))
        guard !Task.isCancelled else { return }
        isSearching = true
        var filter = QueryFilter()
        filter.type = .channels
        let session = SharedEngine.searchSession(
            text, filter: filter, exactQuery: false,
            blockedChannelIds: library.data.blockedChannels.map(\.id), watchedIds: [])
        do {
            let page = try await session.page(nil)
            guard !Task.isCancelled else { return }
            results = page.items.compactMap { item in
                if case .channel(let found) = item { found.channel } else { nil }
            }
        } catch {
            guard !Task.isCancelled else { return }
            failed = true
        }
        isSearching = false
    }
}

struct OnboardingAlerts: View {
    @AppStorage("notifNewVideosEnabled") private var newVideoAlerts = true
    @State private var status = UNAuthorizationStatus.notDetermined

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    if status == .authorized {
                        Text("Allowed")
                    } else {
                        Button(status == .denied ? "Open System Settings…" : "Allow…") { allow() }
                    }
                } label: {
                    Text("Allow notifications")
                    if status != .authorized { Text("macOS asks you once") }
                }
                Toggle(isOn: $newVideoAlerts) {
                    Text("New video alerts")
                    Text("From channels you subscribe to")
                }
            } footer: {
                Text("You can change these any time in Settings.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task { await check() }
        // Coming back from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await check() }
        }
    }

    private func check() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private func allow() {
        if status == .denied {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
            return
        }
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            await check()
        }
    }
}

/// The Flow backup import from Settings. Android's imports from other apps aren't on the Mac yet.
struct OnboardingImport: View {
    @Binding var imports: Int
    @State private var importer = BackupImporter()
    @State private var choosingFile = false

    var body: some View {
        Form {
            Section {
                LabeledContent {
                    Button("Choose Backup…") { choosingFile = true }
                        .disabled(importer.isWorking)
                } label: {
                    Text("Flow backup")
                    Text("A master backup or app data file from your phone")
                }
                if imports > 0 {
                    Label("Imported", systemImage: "checkmark.circle.fill").foregroundStyle(.secondary)
                }
            } footer: {
                Text("Everything here is optional. Settings has the same import.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.zip, .json]) { result in
            switch result {
            case .success(let url): Task { await importer.open(url) }
            case .failure(let error): importer.errorMessage = error.localizedDescription
            }
        }
        .sheet(item: $importer.opened) { opened in
            BackupImportSheet(importer: importer, opened: opened)
        }
        .onChange(of: importer.report != nil) { _, imported in
            if imported { imports += 1 }
        }
        .alert("Backup", isPresented: Binding(
            get: { importer.opened == nil && importer.errorMessage != nil },
            set: { if !$0 { importer.errorMessage = nil } }
        )) {} message: {
            Text(importer.errorMessage ?? "")
        }
    }
}
