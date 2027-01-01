import SwiftUI
import FlowCore

extension SettingsPage {
    static let discoverChannels = SettingsPage(
        id: "discover_channels", title: "Discover channels", symbol: "person.crop.circle.badge.plus", parent: "taste",
        settings: [DiscoverChannelsSettings.search]
    ) { DiscoverChannelsSettings() }
}

/// Android's "Discover channels": the channel search of first-run setup, plus channels you
/// already watch and ones listed next to yours.
struct DiscoverChannelsSettings: View {
    static let search = SettingInfo("Search channels", keywords: ["subscribe", "find"])

    @Environment(LibraryModel.self) private var library
    @Environment(NotificationsModel.self) private var notifications
    @State private var searches: [String] = []
    @State private var neighbours: [NeighbourSuggestion] = []
    @State private var remembered: [TasteChannel] = []
    @State private var added: [Channel] = []
    @State private var belled: Set<String> = []

    var body: some View {
        OnboardingChannels(topics: searches, added: $added, belled: $belled,
                           suggestions: suggestions)
            .task {
                searches = (try? await SharedRecommendations.channelSearches()) ?? []
                neighbours = (try? await SharedRecommendations.neighbourChannels()) ?? []
                remembered = (try? await SharedRecommendations.rememberedChannels()) ?? []
                belled = notifications.belled
            }
    }

    private var suggestions: [ChannelSuggestions] {
        var groups: [ChannelSuggestions] = []
        if !neighbours.isEmpty {
            groups.append(ChannelSuggestions(
                title: "Channels like yours",
                footer: "Channels YouTube lists next to several of the ones you follow or watch.",
                channels: neighbours.map { neighbour in
                    var channel = Channel(id: neighbour.id, name: neighbour.name)
                    if let first = neighbour.pointers.first {
                        let pair = neighbour.pointers.count > 1 ? "\(first) and \(neighbour.pointers[1])" : first
                        channel.subscriberText = "A channel like \(pair)"
                    }
                    return channel
                }))
        }
        if !remembered.isEmpty {
            groups.append(ChannelSuggestions(
                title: "Channels you keep watching",
                footer: "Channels you have watched a few times without subscribing.",
                channels: remembered.map { Channel(id: $0.id, name: $0.name.isEmpty ? $0.id : $0.name) }))
        }
        return groups
    }
}
