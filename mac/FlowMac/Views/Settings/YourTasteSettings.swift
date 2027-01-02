import SwiftUI
import FlowCore
import UniformTypeIdentifiers

extension SettingsPage {
    static let yourTaste = SettingsPage(
        id: "taste", title: "Your taste", symbol: "brain.head.profile",
        settings: [
            YourTasteSettings.persona, YourTasteSettings.shape, YourTasteSettings.interests,
            YourTasteSettings.narrow, YourTasteSettings.allInterests,
            YourTasteSettings.favoured, YourTasteSettings.remembered, YourTasteSettings.recap,
            YourTasteSettings.hidden, YourTasteSettings.discover, YourTasteSettings.engine,
            YourTasteSettings.exportProfile, YourTasteSettings.importProfile, YourTasteSettings.reset,
            YourTasteSettings.deepFlow, YourTasteSettings.deepFlowDuration, YourTasteSettings.deepFlowHistory,
            YourTasteSettings.deepFlowOnSearch,
        ]
    ) { YourTasteSettings() }
}

/// Android's "Your taste", in its order: how the engine sees you, and what changes that.
struct YourTasteSettings: View {
    static let persona = SettingInfo("Your persona", keywords: ["profile maturity", "algorithm", "recommendations", "FlowNeuro"])
    static let shape = SettingInfo("Taste shape", keywords: ["chart", "radar", "pacing", "complexity", "duration", "live", "breadth"])
    static let interests = SettingInfo("Interests", keywords: ["topics", "boost", "block", "your picks"])
    static let narrow = SettingInfo("Stay close to my interests", "Fewer loosely related videos and fewer new finds",
                                    keywords: ["narrow", "focus", "strict", "broad", "exploration", "discovery"])
    static let allInterests = SettingInfo("All interests", "Every group Flow learned, to open and clean up")
    static let favoured = SettingInfo("Channels it favours", keywords: ["block channel"])
    static let remembered = SettingInfo("Channels you keep watching", keywords: ["channel memory"])
    static let recap = SettingInfo("Flow Recap", keywords: ["statistics", "stats"])
    static let hidden = SettingInfo("Hidden from you", "Blocked topics and channels", keywords: ["blocked", "unblock"])
    static let discover = SettingInfo("Discover channels", "Search channels and subscribe, as at setup")
    static let engine = SettingInfo("Engine details", keywords: ["diagnostics", "interactions"])
    static let exportProfile = SettingInfo("Export video profile", keywords: ["backup", "brain"])
    static let importProfile = SettingInfo("Import video profile", keywords: ["restore", "brain"])
    static let reset = SettingInfo("Reset video profile", "Home starts learning from scratch", keywords: ["recommendations"])
    static let deepFlow = SettingInfo("Deep Flow Mode", "Pause learning and search history", keywords: ["private", "incognito"])
    static let deepFlowDuration = SettingInfo("Auto-disable after", "Learning resumes automatically", keywords: ["Deep Flow"])
    static let deepFlowHistory = SettingInfo("Save to watch history", "Keep watch history without teaching recommendations",
                                             keywords: ["Deep Flow"])
    static let deepFlowOnSearch = SettingInfo("Show on search", "A Deep Flow switch above recent searches", keywords: ["Deep Flow"])

    @Environment(LibraryModel.self) private var library
    @AppStorage("deepFlowActive") private var deepFlowActive = false
    @AppStorage("deepFlowExpireHours") private var deepFlowHours = 4
    @AppStorage("deepFlowSaveToHistory") private var deepFlowSavesHistory = false
    @AppStorage("deepFlowOnSearch") private var deepFlowShowsOnSearch = false
    @AppStorage("homeNarrowTaste") private var narrowTaste = false
    @State private var confirmingReset = false
    /// The group waiting for "Remove" to be confirmed.
    @State private var removing: TasteGroup?
    @State private var details = TasteDetails()
    @State private var hiddenTopics = 0
    @State private var remembered: [TasteChannel] = []
    @State private var profile: ProfileFile?
    @State private var exporting = false
    @State private var importing = false
    @State private var status: String?

    var body: some View {
        Form {
            if deepFlowActive {
                Section {
                    Label("Deep Flow is on, learning is paused", systemImage: "eye.slash")
                }
            }
            profileSections
            interestSections
            allInterestsSection
            channelSections
            Section {
                Button { LinkOpener.shared.openRecap() } label: { SettingLabel(Self.recap) }
                    .id(Self.recap.title)
                PageLink(SettingsPage.hiddenContent.id) {
                    LabeledContent {
                        Text(hiddenCount == 0 ? "Nothing hidden" : "\(hiddenCount) hidden")
                    } label: {
                        SettingLabel(Self.hidden)
                    }
                }
                .buttonStyle(.plain)
                .id(Self.hidden.title)
                SettingLink(Self.discover, page: SettingsPage.discoverChannels.id)
            }
            engineSection
            Section("Your data") {
                Button("Export video profile…", action: export).id(Self.exportProfile.title)
                Button("Import video profile…") { importing = true }.id(Self.importProfile.title)
                Button("Reset video profile…", role: .destructive) { confirmingReset = true }
                    .id(Self.reset.title)
                if let status { Text(status).foregroundStyle(.secondary) }
            }
            // Android keeps these on the Settings list; on the Mac they live here.
            Section("Deep Flow") {
                SettingToggle(Self.deepFlow, isOn: Binding(get: { deepFlowActive }, set: { DeepFlow.setActive($0) }))
                SettingPicker(Self.deepFlowDuration, selection: $deepFlowHours) {
                    ForEach(DeepFlow.durations, id: \.self) { hours in
                        Text(hours == 0 ? "Never" : hours == 1 ? "1 hour" : "\(hours) hours").tag(hours)
                    }
                }
                SettingToggle(Self.deepFlowHistory, isOn: $deepFlowSavesHistory)
                SettingToggle(Self.deepFlowOnSearch, isOn: $deepFlowShowsOnSearch)
            }
        }
        .onAppear { library.refreshSharedStats() }
        .task { await reload() }
        .fileExporter(isPresented: $exporting, document: profile, contentType: .json,
                      defaultFilename: "flow_video_profile_\(Date.now.formatted(.iso8601.year().month().day()))") { result in
            if case .failure(let error) = result { status = error.localizedDescription } else { status = "Exported." }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { Task { await load(url) } }
        }
        .confirmationDialog("Reset profile?", isPresented: $confirmingReset) {
            Button("Reset", role: .destructive) {
                Task {
                    await library.resetRecommendations()
                    await reload()
                    status = "Profile reset"
                }
            }
        } message: {
            Text("Flow forgets what it learned from your videos and searches. History, likes, playlists and hidden items stay, and Home still uses them.")
        }
    }

    private var hiddenCount: Int { hiddenTopics + library.data.blockedChannels.count }

    @ViewBuilder
    private var profileSections: some View {
        if let persona = details.persona {
            Section {
                PersonaCard(persona: persona, maturity: details.maturity)
            }
            .id(Self.persona.title)
        }
        if details.profile.count == TasteShapeChart.axes.count, details.now.count == details.profile.count {
            Section(Self.shape.title) {
                TasteShapeChart(profile: details.profile, now: details.now)
            }
            .id(Self.shape.title)
            Section {
                ForEach(TasteShapeChart.axes.indices, id: \.self) { index in
                    TasteMeterRow(title: TasteShapeChart.axes[index], value: details.profile[index],
                                  detail: "Now \(details.now[index].tastePercent)") {
                        Text(details.profile[index].tastePercent)
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var interestSections: some View {
        if !details.picks.isEmpty {
            Section("Your picks") {
                ForEach(details.picks) { pick in
                    TasteMeterRow(title: pick.label, value: nil, detail: "Boosted · \(evidence(pick.evidence))") {
                        TasteMenu(name: pick.label) {
                            Button("Stop boosting") { change { try await SharedRecommendations.setInterest(pick.id, followed: false) } }
                            Button("Block topic") { change { try await SharedRecommendations.setTopicBlocked(pick.id, blocked: true) } }
                        }
                    }
                }
            }
        }
        Section {
            if details.groups.isEmpty {
                Text("Watch a few videos and your interests show up here")
                    .foregroundStyle(.secondary)
            }
            ForEach(details.groups) { group in
                TasteMeterRow(title: group.label, value: group.share, detail: evidence(group.evidence)) {
                    TasteMenu(name: group.label) {
                        // Android offers the group's first three words to block one by one.
                        if let first = group.members.first {
                            Button("Show more like this") {
                                change { try await SharedRecommendations.setInterest(first.id, followed: true) }
                            }
                        }
                        ForEach(group.members.prefix(3)) { topic in
                            Button("Block \(topic.label)") {
                                change { try await SharedRecommendations.setTopicBlocked(topic.id, blocked: true) }
                            }
                        }
                    }
                }
            }
        } header: {
            Text(Self.interests.title)
        } footer: {
            if !details.groups.isEmpty { Text("Boost a topic to see more of it, or block it to see none of it.") }
        }
        .id(Self.interests.title)
    }

    private var allInterestsSection: some View {
        Section {
            SettingToggle(Self.narrow, isOn: $narrowTaste)
            if !details.allGroups.isEmpty {
                DisclosureGroup {
                    ForEach(details.allGroups) { group in
                        DisclosureGroup(group.label) {
                            ForEach(group.members) { topic in
                                TasteMeterRow(title: topic.label, value: nil, detail: evidence(topic.evidence)) {
                                    TasteMenu(name: topic.label) {
                                        Button("Boost") {
                                            change { try await SharedRecommendations.setInterest(topic.id, followed: true) }
                                        }
                                        Button("Remove") {
                                            change { try await SharedRecommendations.forgetTopics(topic.forgets) }
                                        }
                                        Button("Block") {
                                            change { try await SharedRecommendations.setTopicBlocked(topic.id, blocked: true) }
                                        }
                                    }
                                }
                            }
                            Button("Remove this group…", role: .destructive) { removing = group }
                        }
                    }
                } label: {
                    SettingLabel(Self.allInterests)
                }
                .id(Self.allInterests.title)
            }
        }
        .confirmationDialog("Remove this group?", isPresented: Binding(get: { removing != nil },
                                                                     set: { if !$0 { removing = nil } }),
                            presenting: removing) { group in
            Button("Remove", role: .destructive) {
                change { try await SharedRecommendations.forgetTopics(group.keys) }
            }
        } message: { group in
            Text("Flow forgets its \(group.members.count) topics until you watch them again.")
        }
    }

    @ViewBuilder
    private var channelSections: some View {
        if !details.favoured.isEmpty {
            Section(Self.favoured.title) {
                ForEach(details.favoured) { channel in
                    TasteMeterRow(title: name(channel), value: channel.score,
                                  detail: channel.score >= 0.65 ? "Strong" : channel.score >= 0.4 ? "Balanced" : "Cooling") {
                        TasteMenu(name: name(channel)) {
                            Button("Block channel") {
                                library.blockChannel(Channel(id: channel.id, name: name(channel)))
                                details.favoured.removeAll { $0.id == channel.id }
                            }
                        }
                    }
                }
            }
            .id(Self.favoured.title)
        }
        Section {
            ForEach(remembered) { channel in
                LabeledContent(name(channel)) {
                    Button("Remove") { change { try await SharedRecommendations.forgetChannel(channel.id) } }
                        .hoverHelp("Remove \(name(channel))")
                }
            }
            if remembered.isEmpty {
                Text("Watch a channel a few times without subscribing and it shows up here.")
                    .foregroundStyle(.secondary)
            } else {
                Button("Clear channel memory") { change { try await SharedRecommendations.clearChannelMemory() } }
            }
        } header: {
            Text(Self.remembered.title)
        } footer: {
            if !remembered.isEmpty {
                Text("New uploads from these channels show up on Home now and then. Subscribing to a channel or removing it takes it off this list.")
            }
        }
        .id(Self.remembered.title)
    }

    private var engineSection: some View {
        Section(Self.engine.title) {
            ForEach(details.counts, id: \.name) { LabeledContent($0.name, value: $0.value.formatted()) }
            LabeledContent("Query Memory",
                           value: details.recentQueries.isEmpty ? "None yet" : details.recentQueries.joined(separator: "\n"))
            if !details.starterSearches.isEmpty {
                LabeledContent("Starter searches",
                               value: "\(details.starterSearches.joined(separator: ", ")). Used until Flow learns what you watch.")
            }
        }
        .id(Self.engine.title)
    }

    private func evidence(_ count: Int) -> String {
        if count >= 8 { "Watched often" }
        else if count >= 3 { "Watched a few times" }
        else if count > 0 { "Watched once or twice" }
        else { "Not watched yet" }
    }

    /// The engine keeps ids; the library usually knows the name.
    private func name(_ channel: TasteChannel) -> String {
        if !channel.name.isEmpty { return channel.name }
        return library.data.subscriptions.first { $0.id == channel.id }?.name
            ?? library.data.history.first { $0.video.channelId == channel.id }?.video.channelName
            ?? channel.id
    }

    private func reload() async {
        do {
            details = try await SharedRecommendations.tasteDetails(blockedChannelIds: library.data.blockedChannels.map(\.id))
            hiddenTopics = try await SharedRecommendations.topicPreferences().blocked.count
            remembered = try await SharedRecommendations.rememberedChannels()
        } catch {
            status = error.localizedDescription
        }
    }

    private func change(_ work: @escaping () async throws -> Void) {
        Task {
            try? await work()
            await reload()
        }
    }

    private func export() {
        Task {
            do {
                profile = ProfileFile(text: try await SharedRecommendations.exportBrain())
                exporting = true
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private func load(_ url: URL) async {
        do {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let imported = try await SharedRecommendations.importBrain(try String(contentsOf: url, encoding: .utf8))
            status = imported ? "Imported." : "That file isn't a video profile."
            library.refreshSharedStats()
            await reload()
        } catch {
            status = error.localizedDescription
        }
    }
}

/// A video profile on its way to a file, in Android's format.
private struct ProfileFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
