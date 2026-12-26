import FlowCore
import SwiftUI
import UniformTypeIdentifiers

/// Image files picked as playlist covers, copied into Flow so they outlive the file dialog's
/// permission (Android's `PlaylistCoverStore`).
enum PlaylistCovers {
    private static func folder(_ playlistId: String) -> URL {
        let safe = playlistId.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? playlistId
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Flow/playlist-covers/\(safe)", isDirectory: true)
    }

    static func save(_ playlistId: String, image: URL) throws -> URL {
        let folder = folder(playlistId)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // A new name each time, so the previous cover isn't shown from a cache.
        let file = folder.appendingPathComponent("cover-\(Int(Date().timeIntervalSince1970 * 1000)).\(image.pathExtension)")
        try FileManager.default.copyItem(at: image, to: file)
        for old in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where old.lastPathComponent != file.lastPathComponent {
            try? FileManager.default.removeItem(at: old)
        }
        return file
    }

    static func delete(_ playlistId: String) {
        try? FileManager.default.removeItem(at: folder(playlistId))
    }
}

/// A playlist's small picture in the Library.
struct PlaylistThumbnail: View {
    let url: URL?
    let symbol: String

    var body: some View {
        if let url {
            AsyncImage(url: url) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                Rectangle().fill(.quaternary)
            }
            .frame(width: 48, height: 27)
            .clipShape(RoundedRectangle(cornerRadius: 4))
        } else {
            Image(systemName: symbol)
        }
    }
}

/// Android's "Edit playlist": its name and description.
struct PlaylistEditSheet: View {
    let playlist: UserPlaylist
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var about = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Edit Playlist").font(.title2.bold())
            TextField("Name", text: $name)
            TextField("Description", text: $about, axis: .vertical)
                .lineLimit(3...8)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    library.editPlaylist(playlist.id, name: name, description: about)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding()
        .frame(width: 420)
        .onAppear {
            name = playlist.name
            about = playlist.description ?? ""
        }
    }
}

/// Android's cover sheet: the first video's picture, another video's, or an image of your own.
struct PlaylistCoverSheet: View {
    let playlistId: String
    @Environment(LibraryModel.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var choosingFile = false
    @State private var failed = false

    private var playlist: UserPlaylist? { library.data.userPlaylists.first { $0.id == playlistId } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Change Cover").font(.title2.bold())
            HStack {
                Button("Automatic") { choose(nil) }
                    .hoverHelp("Use the first video's picture")
                    .disabled(playlist?.customCover == nil)
                Button("Choose Image…") { choosingFile = true }
            }
            if failed {
                Text("That image couldn't be used.").foregroundStyle(.red)
            }
            Text("From a video").font(.headline)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                    ForEach((playlist?.videos ?? []).filter { $0.thumbnailURL != nil }) { video in
                        Button { choose(video.thumbnailURL) } label: {
                            Color.clear
                                .aspectRatio(16 / 9, contentMode: .fit)
                                .overlay {
                                    AsyncImage(url: video.thumbnailURL) { image in
                                        image.resizable().aspectRatio(contentMode: .fill)
                                    } placeholder: {
                                        Rectangle().fill(.quaternary)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                        .clickable()
                        .hoverHelp(video.title)
                    }
                }
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding()
        .frame(width: 500, height: 460)
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                choose(try PlaylistCovers.save(playlistId, image: url))
            } catch {
                failed = true
            }
        }
    }

    private func choose(_ cover: URL?) {
        library.setPlaylistCover(playlistId, cover)
        dismiss()
    }
}
