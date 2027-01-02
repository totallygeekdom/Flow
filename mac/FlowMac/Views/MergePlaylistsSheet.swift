import SwiftUI
import FlowCore

/// Android's "Merge playlists": pick two or more, in the order they should play, and name the
/// playlist that holds them all.
struct MergePlaylistsSheet: View {
    private struct Source: Identifiable {
        let id: String
        let name: String
        /// Yours carry their videos; a saved YouTube playlist's are loaded when merging.
        let videos: [Video]?
    }

    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    /// The picked playlists' ids, in the order they were picked.
    @State private var picked: [String] = []
    @State private var name = ""
    @State private var deleteOriginals = false
    @State private var merging: Task<Void, Never>?

    private var sources: [Source] {
        let order = library.listOrder
        return order.sorted(library.data.userPlaylists.filter { $0.name != LibraryData.savedShortsName })
            .map { Source(id: $0.id, name: $0.name, videos: $0.videos) }
            + order.sorted(library.data.savedPlaylists).map { Source(id: $0.id, name: $0.title, videos: nil) }
    }

    var body: some View {
        let sources = self.sources
        let chosen = picked.compactMap { id in sources.first { $0.id == id } }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 12) {
            Text("Merge playlists").font(.headline)
            List(sources) { source in
                Toggle(source.name, isOn: Binding(
                    get: { picked.contains(source.id) },
                    set: { on in
                        if on { picked.append(source.id) } else { picked.removeAll { $0 == source.id } }
                    }
                ))
            }
            .frame(height: 240)
            .panelSurface()
            if !chosen.isEmpty {
                Text("Duplicates are skipped. Order: \(chosen.map(\.name).joined(separator: ", "))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }
            TextField("Name", text: $name)
            Toggle("Delete originals", isOn: $deleteOriginals)
            HStack {
                if merging != nil { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Merge") { merge(chosen, into: title) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(chosen.count < 2 || title.isEmpty || merging != nil)
            }
        }
        .padding(20)
        .frame(width: 420)
        .onDisappear { merging?.cancel() }
    }

    private func merge(_ chosen: [Source], into title: String) {
        merging = Task {
            var videos: [Video] = []
            var seen = Set<String>()
            for source in chosen {
                guard let loaded = await videosOf(source) else {
                    if !Task.isCancelled { finish("Couldn’t load “\(source.name)”, so nothing was merged") }
                    return
                }
                videos += loaded.filter { seen.insert($0.id).inserted }
            }
            if Task.isCancelled { return }
            guard !videos.isEmpty else { return finish("These playlists are empty") }
            library.mergePlaylists(Set(chosen.map(\.id)), videos: videos, named: title, deletingOriginals: deleteOriginals)
            dismiss()
        }
    }

    private func finish(_ message: String) {
        library.announce(message)
        dismiss()
    }

    /// Nil when a saved playlist can't be loaded in full.
    private func videosOf(_ source: Source) async -> [Video]? {
        if let videos = source.videos { return videos }
        var videos: [Video] = []
        var continuation: String?
        var seenPages = Set<String>()
        repeat {
            guard let page = try? await SharedEngine.playlist(id: source.id, continuation: continuation) else { return nil }
            videos += page.videos
            continuation = page.continuation
        } while continuation.map { seenPages.insert($0).inserted } ?? false
        return videos
    }
}
