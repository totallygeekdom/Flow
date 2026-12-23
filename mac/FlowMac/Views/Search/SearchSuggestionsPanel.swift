import SwiftUI
import FlowCore

/// Your recent searches first (the newest eight until you ask for all), then YouTube's suggestions.
struct SearchSuggestionsPanel: View {
    let typed: String
    let suggestions: [SearchSuggestionRow]
    let submit: (String) -> Void
    let pick: (SearchHistoryEntry) -> Void
    let fill: (String) -> Void

    @AppStorage("deepFlowOnSearch") private var deepFlowOnSearch = false
    @AppStorage("deepFlowActive") private var deepFlow = false
    @AppStorage("searchHistory") private var stored = ""
    @AppStorage("searchHistoryEnabled") private var historyEnabled = true
    @AppStorage("searchHistoryAutoDelete") private var autoDelete = false
    @AppStorage("searchHistoryRetentionDays") private var retentionDays = 90
    @State private var showingAll = false
    @State private var confirmingClear = false

    private var history: [SearchHistoryEntry] {
        guard historyEnabled else { return [] }
        return SharedEngine.searchHistory(stored, typed: typed, autoDelete: autoDelete, retentionDays: retentionDays)
    }

    var body: some View {
        let history = history
        let shown = showingAll ? history : Array(history.prefix(8))
        // A query already listed from history isn't offered twice.
        let listed = Set(shown.map { normalized($0.query) })
        let remote = suggestions.filter { !listed.contains(normalized($0.text)) }

        VStack(spacing: 0) {
            // Android's switch above recent searches, when "Show on search" is on.
            if deepFlowOnSearch {
                Toggle(isOn: Binding(get: { deepFlow }, set: { DeepFlow.setActive($0) })) {
                    VStack(alignment: .leading) {
                        Text("Deep Flow Mode")
                        Text("Pause learning and search history").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .frame(maxWidth: 720)
                .padding([.top, .horizontal])
            }
            if history.isEmpty && remote.isEmpty {
                ContentUnavailableView(
                    "Search YouTube",
                    systemImage: "magnifyingglass",
                    description: Text("Type in the search field in the toolbar and press Return. You can paste a YouTube link too.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if !history.isEmpty {
                            HStack {
                                Text("Recent Searches").font(.headline).foregroundStyle(.secondary)
                                Spacer()
                                Button("Clear search history") { confirmingClear = true }
                                    .buttonStyle(.link)
                                    .clickable()
                            }
                            .padding(.horizontal, 8)
                            ForEach(shown) { entry in
                                row(systemImage: "clock.arrow.circlepath", imageURL: nil, text: entry.query,
                                    detail: entry.filter?.summary ?? "", action: { pick(entry) }) {
                                    IconButton("Remove", systemImage: "xmark") {
                                        stored = SharedEngine.removingSearch(stored, id: entry.id)
                                    }
                                }
                            }
                            if shown.count < history.count {
                                Button("Show all") { showingAll = true }
                                    .buttonStyle(.link)
                                    .clickable()
                                    .padding(.horizontal, 8)
                            }
                        }
                        ForEach(remote, id: \.text) { suggestion in
                            row(systemImage: "magnifyingglass", imageURL: suggestion.imageURL, text: suggestion.text,
                                detail: suggestion.detail, action: { submit(suggestion.text) }) {
                                IconButton("Put in the search field", systemImage: "arrow.up.left") { fill(suggestion.text) }
                            }
                        }
                    }
                    .padding()
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                }
                .confirmationDialog("Clear Search History?", isPresented: $confirmingClear) {
                    Button("Clear", role: .destructive) {
                        stored = ""
                        Recap.searchHistoryCleared()
                    }
                } message: {
                    Text("Permanently delete all search history.")
                }
            }
        }
    }

    private func row(systemImage: String, imageURL: URL?, text: String, detail: String, action: @escaping () -> Void,
                     @ViewBuilder trailing: () -> some View) -> some View {
        HStack(spacing: 10) {
            Button(action: action) {
                HStack(spacing: 10) {
                    if let imageURL {
                        AsyncImage(url: imageURL) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Circle().fill(.quaternary)
                        }
                        .frame(width: 28, height: 28)
                        .clipShape(Circle())
                    } else {
                        Image(systemName: systemImage).foregroundStyle(.secondary).frame(width: 28)
                    }
                    VStack(alignment: .leading) {
                        Text(text).lineLimit(1)
                        if !detail.isEmpty {
                            Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .clickable()
            trailing().buttonStyle(.borderless).clickable()
        }
        .padding(.horizontal, 8)
    }

    private func normalized(_ query: String) -> String {
        query.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
