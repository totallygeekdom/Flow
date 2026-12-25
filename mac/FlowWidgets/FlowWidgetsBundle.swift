import SwiftUI
import AppKit
import WidgetKit
import AppIntents
import ImageIO

@main
struct FlowWidgetsBundle: WidgetBundle {
    var body: some Widget {
        QuickActionsWidget()
        ContinueWatchingWidget()
        DownloadsWidget()
        PlaylistWidget()
        WeekWidget()
    }
}

/// Where a click goes; the app reads these in App/OpenLinks.swift.
private func link(_ path: String) -> URL {
    URL(string: "flowmac://\(path)") ?? URL(string: "flowmac://home")!
}

// MARK: Timelines

struct FlowEntry: TimelineEntry {
    let date: Date
    var snapshot = WidgetSnapshot()
    /// False until the app has written its first snapshot.
    var hasData = true
    var pictures: [URL: Data] = [:]
    var playlistID = WidgetSnapshot.watchLaterID
    var shortcuts = Shortcut.defaults
}

/// A widget can't load pictures while it draws, so they're fetched with the entry.
private func entry(_ shown: (WidgetSnapshot) -> [WidgetSnapshot.Item]) async -> FlowEntry {
    let saved = WidgetSnapshot.read()
    var entry = FlowEntry(date: .now, snapshot: saved ?? WidgetSnapshot(), hasData: saved != nil)
    await withTaskGroup(of: (URL, Data?).self) { group in
        for url in Set(shown(entry.snapshot).compactMap(\.thumbnail)) where !url.isFileURL {
            group.addTask { (url, await picture(url)) }
        }
        for await (url, data) in group { entry.pictures[url] = data }
    }
    return entry
}

/// A thumbnail cut down to the size it's drawn at. macOS gives a widget very little memory and
/// won't draw one whose pictures are large. It gives up on a slow picture, so the rest still show.
private func picture(_ url: URL) async -> Data? {
    let request = URLRequest(url: url, timeoutInterval: 10)
    guard let data = try? await URLSession.shared.data(for: request).0,
          let source = CGImageSourceCreateWithData(data as CFData, nil),
          let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
              kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceThumbnailMaxPixelSize: 128,
          ] as CFDictionary)
    else { return nil }
    return NSBitmapImageRep(cgImage: small).representation(using: .jpeg, properties: [:])
}

/// What a widget says before there is anything to draw it from.
private let notYet = "Open Flow to fill this widget"

/// The app reloads the widgets when something changes; this is for when it isn't open.
private func timeline(_ entry: FlowEntry) -> Timeline<FlowEntry> {
    Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(3600)))
}

struct ListProvider: TimelineProvider {
    let items: @Sendable (WidgetSnapshot) -> [WidgetSnapshot.Item]

    func placeholder(in context: Context) -> FlowEntry { FlowEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (FlowEntry) -> Void) {
        Task { completion(await entry(items)) }
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<FlowEntry>) -> Void) {
        Task { completion(timeline(await entry(items))) }
    }
}

// MARK: Shared pieces

private struct Picture: View {
    let data: Data?

    var body: some View {
        Group {
            if let data, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .frame(width: 48, height: 27)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

private struct Rows: View {
    let items: [WidgetSnapshot.Item]
    let entry: FlowEntry
    let empty: String

    @Environment(\.widgetFamily) private var family

    private var limit: Int { family == .systemLarge ? 7 : 3 }

    var body: some View {
        if items.isEmpty {
            Text(entry.hasData ? empty : notYet).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 4) {
                ForEach(items.prefix(limit)) { item in
                    Link(destination: link("video/\(item.id)")) {
                        HStack(spacing: 8) {
                            Picture(data: item.thumbnail.flatMap { entry.pictures[$0] })
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title).font(.caption).lineLimit(1)
                                if let left = item.minutesLeft, let progress = item.progress {
                                    HStack(spacing: 4) {
                                        ProgressView(value: progress).frame(width: 40)
                                        Text("\(left) min left")
                                    }
                                    .font(.caption2).foregroundStyle(.secondary)
                                } else {
                                    Text(item.channel).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

private struct Titled<Content: View>: View {
    let title: String
    let symbol: String
    let url: URL
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Link(destination: url) {
                HStack {
                    Label(title, systemImage: symbol).font(.headline).lineLimit(1)
                    Spacer()
                    if let note { Text(note).font(.caption2).foregroundStyle(.secondary) }
                }
            }
            content
        }
        .containerBackground(.background, for: .widget)
    }
}

// MARK: Continue watching and Downloads

struct ContinueWatchingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "continue", provider: ListProvider { Array($0.continueWatching.prefix(7)) }) { entry in
            Titled(title: "Continue watching", symbol: "play.circle", url: link("history")) {
                Rows(items: entry.snapshot.continueWatching, entry: entry,
                     empty: "Videos you watch will appear here")
            }
        }
        .configurationDisplayName("Continue watching")
        .description("Pick up videos where you left off")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct DownloadsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "downloads", provider: ListProvider { Array($0.downloads.prefix(7)) }) { entry in
            let running = entry.snapshot.downloading
            Titled(title: "Downloads", symbol: "arrow.down.circle", url: link("downloads"),
                   note: running > 0 ? "\(running) downloading" : nil) {
                Rows(items: entry.snapshot.downloads, entry: entry, empty: "Your downloads will appear here")
            }
        }
        .configurationDisplayName("Downloads")
        .description("Play your downloaded videos")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

// MARK: Quick actions

/// Android's shortcuts, less Recognize and Music. Search is always there.
enum Shortcut: String, AppEnum {
    case downloads, history, shorts, subscriptions, library

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Shortcut"
    static let caseDisplayRepresentations: [Shortcut: DisplayRepresentation] = [
        .downloads: "Downloads", .history: "History", .shorts: "Shorts",
        .subscriptions: "Subscriptions", .library: "Library",
    ]
    static let defaults: [Shortcut] = [.downloads, .history]

    var title: String {
        switch self {
        case .downloads: "Downloads"
        case .history: "History"
        case .shorts: "Shorts"
        case .subscriptions: "Subscriptions"
        case .library: "Library"
        }
    }

    var symbol: String {
        switch self {
        case .downloads: "arrow.down.circle"
        case .history: "clock.arrow.circlepath"
        case .shorts: "bolt.square"
        case .subscriptions: "rectangle.stack.badge.play"
        case .library: "books.vertical"
        }
    }
}

struct QuickActionsIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Quick actions"
    static let description = IntentDescription("Choose up to four. Search is always there.")

    /// Nil until you choose, which shows Android's starting two.
    @Parameter(title: "Shortcuts")
    var shortcuts: [Shortcut]?
}

struct QuickActionsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FlowEntry { FlowEntry(date: .now) }

    func snapshot(for configuration: QuickActionsIntent, in context: Context) async -> FlowEntry {
        FlowEntry(date: .now, shortcuts: Array((configuration.shortcuts ?? Shortcut.defaults).prefix(4)))
    }

    func timeline(for configuration: QuickActionsIntent, in context: Context) async -> Timeline<FlowEntry> {
        Timeline(entries: [await snapshot(for: configuration, in: context)], policy: .never)
    }
}

struct QuickActionsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "quick", intent: QuickActionsIntent.self, provider: QuickActionsProvider()) { entry in
            VStack(spacing: 10) {
                Link(destination: link("search")) {
                    Label("Search Flow", systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                        .background(.quaternary, in: Capsule())
                }
                HStack {
                    ForEach(entry.shortcuts, id: \.self) { shortcut in
                        Link(destination: link(shortcut.rawValue)) {
                            VStack(spacing: 4) {
                                Image(systemName: shortcut.symbol).font(.title3)
                                Text(shortcut.title).font(.caption2).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Quick actions")
        .description("Search Flow and jump to downloads or history")
        .supportedFamilies([.systemMedium])
    }
}

// MARK: Playlist

struct PlaylistChoice: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Playlist"
    static let defaultQuery = PlaylistQuery()

    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct PlaylistQuery: EntityQuery {
    private var all: [PlaylistChoice] {
        (WidgetSnapshot.read()?.playlists ?? []).map { PlaylistChoice(id: $0.id, name: $0.name) }
    }

    func entities(for identifiers: [String]) async throws -> [PlaylistChoice] {
        all.filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [PlaylistChoice] { all }

    func defaultResult() async -> PlaylistChoice? { all.first }
}

struct PlaylistIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Playlist"
    static let description = IntentDescription("Watch Later or any playlist")

    @Parameter(title: "Playlist")
    var playlist: PlaylistChoice?
}

struct PlaylistProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FlowEntry { FlowEntry(date: .now) }

    func snapshot(for configuration: PlaylistIntent, in context: Context) async -> FlowEntry {
        let chosen = configuration.playlist?.id ?? WidgetSnapshot.watchLaterID
        var found = await entry { $0.playlists.first { $0.id == chosen }?.items ?? [] }
        found.playlistID = chosen
        return found
    }

    func timeline(for configuration: PlaylistIntent, in context: Context) async -> Timeline<FlowEntry> {
        let found = await snapshot(for: configuration, in: context)
        return Timeline(entries: [found], policy: .after(.now.addingTimeInterval(3600)))
    }
}

struct PlaylistWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "playlist", intent: PlaylistIntent.self, provider: PlaylistProvider()) { entry in
            let playlist = entry.snapshot.playlists.first { $0.id == entry.playlistID }
            Titled(title: playlist?.name ?? "Playlist",
                   symbol: entry.playlistID == WidgetSnapshot.watchLaterID ? "clock" : "music.note.list",
                   url: link("playlist/\(entry.playlistID)"),
                   note: playlist.map { "\($0.count) video\($0.count == 1 ? "" : "s")" }) {
                Rows(items: playlist?.items ?? [], entry: entry,
                     empty: playlist == nil ? "Choose a playlist" : "Nothing here yet")
            }
        }
        .configurationDisplayName("Playlist")
        .description("Watch Later or any playlist, one click from playing")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

// MARK: Your week

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "week", provider: ListProvider { _ in [] }) { entry in
            let days = entry.snapshot.week
            let longest = max(days.map(\.watchedMs).max() ?? 0, 1)
            let minutes = days.reduce(0) { $0 + $1.watchedMs } / 60_000
            Link(destination: link("recap")) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Last 7 days").font(.caption).foregroundStyle(.secondary)
                    Text(!entry.hasData ? notYet : minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min")
                        .font(entry.hasData ? .title2.bold() : .caption).foregroundStyle(.tint)
                    Spacer(minLength: 0)
                    HStack(alignment: .bottom, spacing: 4) {
                        ForEach(days, id: \.date) { day in
                            VStack(spacing: 2) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(day.date == days.last?.date ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary))
                                    .frame(height: 4 + 40 * CGFloat(day.watchedMs) / CGFloat(longest))
                                Text(initial(day.date)).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .containerBackground(.background, for: .widget)
            .widgetURL(link("recap"))
        }
        .configurationDisplayName("Your week")
        .description("Your watching over the last seven days")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// The weekday's first letter.
private func initial(_ date: String) -> String {
    let format = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
    guard let day = try? Date(date, strategy: format) else { return "" }
    return day.formatted(.dateTime.weekday(.narrow))
}
