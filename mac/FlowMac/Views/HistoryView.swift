import SwiftUI
import FlowCore

struct HistoryPage: Hashable {
    /// Opens on the Unfinished chip, as Home's Continue watching does.
    var unfinished = false
}
struct SavedShortsPage: Hashable {}

/// A playlist of yours in the Library. Saved Shorts opens as a grid of Shorts, as on Android.
struct PlaylistLink: View {
    let playlist: UserPlaylist

    var body: some View {
        if playlist.name == LibraryData.savedShortsName {
            NavigationLink(value: SavedShortsPage()) { label }
        } else {
            NavigationLink(value: playlist) { label }
        }
    }

    private var label: some View {
        Label {
            Text(playlist.name)
            Text("\(playlist.videos.count) videos").foregroundStyle(.secondary)
        } icon: {
            PlaylistThumbnail(url: playlist.coverURL,
                              symbol: playlist.name == LibraryData.savedShortsName ? "play.square.stack" : "music.note.list")
        }
        .clickable()
    }
}

struct SavedShortsView: View {
    @Environment(LibraryModel.self) private var library

    var body: some View {
        let shorts = library.data.savedShortsPlaylist?.videos ?? []
        ScrollView {
            if shorts.isEmpty {
                ContentUnavailableView("No Saved Shorts", systemImage: "play.square.stack")
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 180), spacing: 14, alignment: .top)],
                          spacing: 18) {
                    ForEach(Array(shorts.enumerated()), id: \.element.id) { index, short in
                        ShortsLink(ShortsSelection(shorts: shorts, index: index)) {
                            ShortCard(video: short)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            VideoMenuItems(video: short) {
                                Button("Remove from Saved Shorts", systemImage: "trash", role: .destructive) {
                                    library.unsaveShort(short)
                                }
                            }
                        }
                    }
                }
                .padding()
            }
        }
        .pageTitle(LibraryData.savedShortsName)
    }
}

/// A watched video with how far you got.
struct HistoryRow: View {
    let entry: HistoryEntry
    var remove: (() -> Void)?

    @Environment(LibraryModel.self) private var library

    var body: some View {
        HStack {
            VideoLink(entry.video) {
                HStack {
                    VideoRow(video: entry.video)
                        .overlay(alignment: .bottomLeading) {
                            if entry.progress > 0 {
                                ProgressView(value: entry.progress)
                                    .tint(.red)
                                    .frame(width: 168)
                                    .controlSize(.mini)
                            }
                        }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .clickable()
            if let remove {
                IconButton("Remove from history", systemImage: "xmark", action: remove)
                    .buttonStyle(.plain)
                    .clickable()
            }
        }
        .contextMenu {
            VideoMenuItems(video: entry.video) {
                Button("Remove from History", systemImage: "trash") {
                    if let remove { remove() } else { library.removeFromHistory(entry.id) }
                }
            }
        }
    }
}

/// Android's History page: search, what kind, newest or oldest, the year, days under headings,
/// Shorts in a row of their own, and Undo after removing one.
struct HistoryView: View {
    private enum Kind: String, CaseIterable {
        case all = "All", unfinished = "Unfinished", videos = "Videos", shorts = "Shorts"
    }

    @Environment(LibraryModel.self) private var library
    @AppStorage("shortsContentEnabled") private var shortsEnabled = true
    @AppStorage("hideWatchedVideosFromHome") private var hideWatched = false
    @State private var query = ""
    @State private var kind: Kind

    init(unfinished: Bool = false) {
        _kind = State(initialValue: unfinished ? .unfinished : .all)
    }
    @State private var oldestFirst = false
    @State private var year: Int?
    @State private var removed: HistoryEntry?
    @State private var confirmingClear = false
    @State private var confirmingShorts = false

    private var entries: [HistoryEntry] {
        let text = query.trimmingCharacters(in: .whitespaces)
        let blocked = Set(library.data.blockedChannels.map(\.id))
        let found = library.data.history.filter { entry in
            let isShort = entry.video.isShort == true
            if isShort && !shortsEnabled { return false }
            if kind == .videos && isShort || kind == .shorts && !isShort { return false }
            if kind == .unfinished && (isShort || !WatchRules.isUnfinished(
                fraction: entry.progress, duration: entry.video.duration, hideWatched: hideWatched)) { return false }
            if let channel = entry.video.channelId, blocked.contains(channel) { return false }
            if let year, Calendar.current.component(.year, from: entry.watchedAt) != year { return false }
            return text.isEmpty || entry.video.title.localizedCaseInsensitiveContains(text)
                || entry.video.channelName.localizedCaseInsensitiveContains(text)
        }
        return found.sorted { oldestFirst ? $0.watchedAt < $1.watchedAt : $0.watchedAt > $1.watchedAt }
    }

    private struct Day: Identifiable {
        let id: Date
        var entries: [HistoryEntry]
    }

    /// The entries, cut where the day changes.
    private func days(_ entries: [HistoryEntry]) -> [Day] {
        var days: [Day] = []
        for entry in entries {
            let day = Calendar.current.startOfDay(for: entry.watchedAt)
            if days.last?.id == day {
                days[days.count - 1].entries.append(entry)
            } else {
                days.append(Day(id: day, entries: [entry]))
            }
        }
        return days
    }

    private func title(of day: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        let age = calendar.dateComponents([.day], from: day, to: calendar.startOfDay(for: .now)).day ?? 0
        if age > 0 && age < 7 { return day.formatted(.dateTime.weekday(.wide)) }
        return day.formatted(date: .long, time: .omitted)
    }

    var body: some View {
        let shown = entries
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8, pinnedViews: [.sectionHeaders]) {
                filters
                if shown.isEmpty {
                    let done = kind == .unfinished && !library.data.history.isEmpty && year == nil
                        && query.trimmingCharacters(in: .whitespaces).isEmpty
                    ContentUnavailableView(
                        library.data.history.isEmpty ? "No Watch History"
                            : done ? "Nothing left half-watched" : "No matching history",
                        systemImage: "clock",
                        description: Text(library.data.history.isEmpty ? "Videos you watch will appear here"
                            : done ? "Videos you stop partway through will appear here"
                            : "Try a different search or filter"))
                }
                ForEach(days(shown)) { group in
                    Section {
                        let shorts = group.entries.filter { $0.video.isShort == true }
                        ForEach(group.entries.filter { $0.video.isShort != true }) { entry in
                            HistoryRow(entry: entry) { remove(entry) }
                        }
                        if !shorts.isEmpty { shortsRow(shorts) }
                    } header: {
                        Text(title(of: group.id))
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                            .background(.background)
                    }
                }
            }
            .padding()
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) { undoBar }
        .pageTitle("History")
        .searchable(text: $query, prompt: "Search watch history")
        .pageToolbar {
            Menu {
                if shortsEnabled {
                    Button("Delete Shorts from History") { confirmingShorts = true }
                        .disabled(!library.data.history.contains { $0.video.isShort == true })
                }
                Button("Clear All", role: .destructive) { confirmingClear = true }
                    .disabled(library.data.history.isEmpty)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .tooltip("More options")
        }
        .confirmationDialog("Clear watch history?", isPresented: $confirmingClear) {
            Button("Clear", role: .destructive) {
                library.clearHistory()
                removed = nil
            }
        } message: {
            Text("This will remove all videos from your watch history. This action cannot be undone.")
        }
        .confirmationDialog("Delete Shorts?", isPresented: $confirmingShorts) {
            Button("Delete", role: .destructive) { library.clearShortsHistory() }
        } message: {
            Text("This removes all Shorts from your watch history. Other videos are kept.")
        }
    }

    private var filters: some View {
        HStack(spacing: 8) {
            Picker("Show", selection: $kind) {
                ForEach(Kind.allCases.filter { shortsEnabled || $0 != .shorts }, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .labelsHidden()
            .fixedSize()
            FilterMenu(title: "Sort", current: oldestFirst ? "Oldest first" : "Newest first", selection: $oldestFirst) {
                Text("Newest first").tag(false)
                Text("Oldest first").tag(true)
            }
            FilterMenu(title: "Year", current: year.map { String($0) } ?? "All years", selection: $year) {
                Text("All years").tag(Int?.none)
                ForEach(Set(library.data.history.map { Calendar.current.component(.year, from: $0.watchedAt) })
                    .sorted(by: >), id: \.self) { Text(String($0)).tag(Int?.some($0)) }
            }
        }
        .clickable()
    }

    private func shortsRow(_ entries: [HistoryEntry]) -> some View {
        let videos = entries.map(\.video)
        return ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    ShortsLink(ShortsSelection(shorts: videos, index: index)) {
                        ShortCard(video: entry.video)
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .topTrailing) {
                        IconButton("Remove from history", systemImage: "xmark.circle.fill") { remove(entry) }
                            .buttonStyle(.plain)
                            .font(.title3)
                            .padding(4)
                            .clickable()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var undoBar: some View {
        if let entry = removed {
            HStack {
                Text("Removed from history")
                Button("Undo") {
                    library.restoreHistory(entry)
                    removed = nil
                }
                .capsuleButton()
            }
            .padding(10)
            .glassEffect()
            .padding(.bottom, 8)
            .task(id: entry.id) {
                try? await Task.sleep(for: .seconds(5))
                if !Task.isCancelled { removed = nil }
            }
        }
    }

    private func remove(_ entry: HistoryEntry) {
        library.removeFromHistory(entry.id)
        removed = entry
    }
}
