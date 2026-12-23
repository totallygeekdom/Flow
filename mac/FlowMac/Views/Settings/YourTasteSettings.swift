import SwiftUI
import FlowCore
import UniformTypeIdentifiers

extension SettingsPage {
    static let yourTaste = SettingsPage(
        id: "taste", title: "Your taste", symbol: "brain.head.profile",
        settings: [
            YourTasteSettings.hidden, YourTasteSettings.learned, YourTasteSettings.reset, YourTasteSettings.deepFlow,
            YourTasteSettings.favoured, YourTasteSettings.remembered, YourTasteSettings.engine,
            YourTasteSettings.exportProfile, YourTasteSettings.importProfile,
            YourTasteSettings.deepFlowDuration, YourTasteSettings.deepFlowHistory, YourTasteSettings.deepFlowOnSearch,
        ]
    ) { YourTasteSettings() }
}

/// Android's "Your taste": what FlowNeuro has learned, and what you've hidden from it.
struct YourTasteSettings: View {
    static let hidden = SettingInfo("Hidden from you", "Blocked channels and hidden Shorts", keywords: ["blocked", "unblock"])
    static let learned = SettingInfo("Videos learned from", keywords: ["recommendations", "interests", "FlowNeuro"])
    static let reset = SettingInfo("Reset Recommendations", "Home starts learning from scratch")

    static let favoured = SettingInfo("Channels it favours", keywords: ["block channel"])
    static let remembered = SettingInfo("Channels you keep watching", keywords: ["channel memory"])
    static let engine = SettingInfo("Engine details", keywords: ["diagnostics", "interactions"])
    static let exportProfile = SettingInfo("Export video profile", keywords: ["backup", "brain"])
    static let importProfile = SettingInfo("Import video profile", keywords: ["restore", "brain"])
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
    @State private var confirmingReset = false
    @State private var details = TasteDetails()
    @State private var remembered: [TasteChannel] = []
    @State private var profile: ProfileFile?
    @State private var exporting = false
    @State private var importing = false
    @State private var status: String?

    var body: some View {
        Form {
            Section {
                LabeledContent(Self.learned.title, value: library.totalInteractions.formatted())
                    .id(Self.learned.title)
                LabeledContent("Top interests", value: library.topInterests(limit: 5).joined(separator: ", "))
            }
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
            channelSections
            Section {
                SettingLink(Self.hidden, page: SettingsPage.hiddenContent.id)
            }
            Section(Self.engine.title) {
                ForEach(details.counts, id: \.name) { LabeledContent($0.name, value: $0.value.formatted()) }
                LabeledContent("Query Memory",
                               value: details.recentQueries.isEmpty ? "None yet" : details.recentQueries.joined(separator: "\n"))
            }
            .id(Self.engine.title)
            Section("Your data") {
                Button("Export video profile…", action: export).id(Self.exportProfile.title)
                Button("Import video profile…") { importing = true }.id(Self.importProfile.title)
                Button("Reset Recommendations…", role: .destructive) { confirmingReset = true }
                    .id(Self.reset.title)
                if let status { Text(status).foregroundStyle(.secondary) }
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
        .confirmationDialog("Reset what FlowNeuro has learned?", isPresented: $confirmingReset) {
            Button("Reset", role: .destructive) {
                library.resetRecommendations()
                Task { await reload() }
            }
        } message: {
            Text("Your subscriptions and history stay. Home starts learning from scratch.")
        }
    }

    @ViewBuilder
    private var channelSections: some View {
        if !details.favoured.isEmpty {
            Section(Self.favoured.title) {
                ForEach(details.favoured) { channel in
                    LabeledContent {
                        IconButton("Block channel", systemImage: "nosign") {
                            library.blockChannel(Channel(id: channel.id, name: name(channel)))
                            details.favoured.removeAll { $0.id == channel.id }
                        }
                    } label: {
                        Text(name(channel))
                        Text(channel.score >= 0.65 ? "Strong" : channel.score >= 0.4 ? "Balanced" : "Cooling")
                    }
                }
            }
            .id(Self.favoured.title)
        }
        Section {
            ForEach(remembered) { channel in
                LabeledContent(name(channel)) {
                    IconButton("Remove", systemImage: "xmark") {
                        change { try await SharedRecommendations.forgetChannel(channel.id) }
                    }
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
            Text("New uploads from these channels show up on Home now and then. Subscribing to a channel or removing it takes it off this list.")
        }
        .id(Self.remembered.title)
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
            details = try await SharedRecommendations.tasteDetails()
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
