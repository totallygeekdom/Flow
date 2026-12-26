import SwiftUI

extension SettingsPage {
    static let topics = SettingsPage(
        id: "topics", title: "Interests & blocked topics", symbol: "heart.text.square",
        settings: [TopicSettings.addInterest, TopicSettings.block, TopicSettings.quickAdd]
    ) { TopicSettings() }
}

/// Android's "Interests & blocked topics": what recommendations lean towards and the ones they avoid.
struct TopicSettings: View {
    static let addInterest = SettingInfo("Add Custom Interest", keywords: ["interests", "topics", "recommendations"])
    static let block = SettingInfo("Block a Topic", keywords: ["not interested", "hide", "mute"])
    static let quickAdd = SettingInfo("Quick Add", "Common topics to block")

    /// Android's suggestions for blocking.
    private static let suggestions = ["ASMR", "Unboxing", "Reaction", "Vlogs", "News", "Politics", "Gaming",
                                      "Clickbait", "Drama", "Gossip", "Challenge", "Family vlog"]

    @State private var showsBlocked = false
    @State private var interests: [String] = []
    @State private var blocked: [String] = []
    @State private var custom = ""
    @State private var topicToBlock = ""
    @State private var errorMessage: String?

    private let catalog = SharedRecommendations.topicCatalog

    var body: some View {
        Form {
            Picker("Show", selection: $showsBlocked) {
                Text("Interests").tag(false)
                Text("Blocked").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if let errorMessage {
                Text(errorMessage).foregroundStyle(.red)
            }
            if showsBlocked { blockedSections } else { interestSections }
        }
        .task { await reload() }
    }

    @ViewBuilder
    private var interestSections: some View {
        ForEach(catalog, id: \.name) { category in
            Section(category.name) {
                chips(category.topics) { topic in
                    Toggle(topic, isOn: Binding(
                        get: { interests.contains(topic) },
                        set: { follow(topic, $0) }
                    ))
                    .toggleStyle(.button)
                }
            }
        }
        let catalogued = Set(catalog.flatMap(\.topics))
        let typed = interests.filter { !catalogued.contains($0) }.sorted()
        if !typed.isEmpty {
            Section("Your topics") {
                chips(typed) { topic in
                    removable(topic, help: "Remove this topic") { follow(topic, false) }
                }
            }
        }
        Section {
            HStack {
                TextField(Self.addInterest.title, text: $custom, prompt: Text("Type a topic"))
                    .onSubmit(addCustom)
                Button("Add", action: addCustom).disabled(custom.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .id(Self.addInterest.title)
        }
    }

    @ViewBuilder
    private var blockedSections: some View {
        Section {
            HStack {
                TextField(Self.block.title, text: $topicToBlock, prompt: Text("e.g. ASMR"))
                    .onSubmit(blockTyped)
                Button("Block", action: blockTyped).disabled(topicToBlock.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .id(Self.block.title)
        } footer: {
            Text("Videos about these topics won't be recommended. You can also tap Not interested on any video.")
        }
        let remaining = Self.suggestions.filter { !blocked.contains($0.lowercased()) }
        if !remaining.isEmpty {
            Section(Self.quickAdd.title) {
                chips(remaining) { topic in
                    Button(topic) { block(topic, true) }
                }
            }
            .id(Self.quickAdd.title)
        }
        if !blocked.isEmpty {
            Section("Currently blocked") {
                chips(blocked) { topic in
                    removable(topic, help: "Unblock this topic") { block(topic, false) }
                }
            }
        }
    }

    private func chips(_ topics: [String], @ViewBuilder chip: @escaping (String) -> some View) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading, spacing: 8) {
            ForEach(topics, id: \.self) { chip($0) }
        }
    }

    private func removable(_ topic: String, help: String, remove: @escaping () -> Void) -> some View {
        Button(action: remove) { Label(topic, systemImage: "xmark") }
            .hoverHelp(help)
    }

    private func addCustom() {
        follow(custom, true)
        custom = ""
    }

    private func blockTyped() {
        block(topicToBlock, true)
        topicToBlock = ""
    }

    private func follow(_ topic: String, _ on: Bool) {
        change { try await SharedRecommendations.setInterest(topic, followed: on) }
    }

    private func block(_ topic: String, _ on: Bool) {
        change { try await SharedRecommendations.setTopicBlocked(topic, blocked: on) }
    }

    private func change(_ work: @escaping () async throws -> Void) {
        Task {
            do {
                try await work()
                await reload()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func reload() async {
        do {
            (interests, blocked) = try await SharedRecommendations.topicPreferences()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
