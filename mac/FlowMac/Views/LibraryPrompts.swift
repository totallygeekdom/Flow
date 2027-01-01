import FlowCore
import SwiftUI

/// The sheets and prompts a video's menus can ask for. The app's window and the full screen
/// window both have them, and only the one in front shows them.
struct LibraryPrompts: ViewModifier {
    let active: Bool
    @Environment(LibraryModel.self) private var library
    @Environment(DownloadManager.self) private var downloads
    @State private var playlistName = ""

    func body(content: Content) -> some View {
        content
        .modifier(PlayOnConsent(active: active))
        // The Download button's sheet, for whichever page asked.
        .sheet(item: Binding(
            get: { active ? downloads.sheetVideo.flatMap { $0.id == downloads.panelHost ? nil : $0 } : nil },
            set: { if active { downloads.sheetVideo = $0 } }
        )) { video in
            DownloadSheet(video: video)
        }
        // Details, from any video's right-click menu.
        .sheet(item: Binding(get: { active ? library.detailsVideo : nil }, set: { if active { library.detailsVideo = $0 } })) { video in
            VideoDetailsSheet(video: video)
        }
        .sheet(item: Binding(get: { active ? library.collaboratorRequest : nil }, set: { if active { library.collaboratorRequest = $0 } })) { request in
            CollaboratorSheet(request: request)
        }
        .sheet(item: Binding(get: { active ? library.aiReportVideo : nil }, set: { if active { library.aiReportVideo = $0 } })) { video in
            AiReportSheet(video: video)
        }
        .sheet(item: Binding(get: { active ? library.noteChannel : nil }, set: { if active { library.noteChannel = $0 } })) { channel in
            ChannelNoteSheet(channel: channel)
        }
        .newGroupPrompt(for: Binding(get: { active ? library.newGroupChannel : nil }, set: { if active { library.newGroupChannel = $0 } }),
                        model: library.subscriptions)
        // Asks for a playlist's name when something sets `library.nameRequest`.
        .alert(
            library.nameRequest?.renaming == nil ? "New Playlist" : "Rename Playlist",
            isPresented: Binding(get: { active && library.nameRequest != nil },
                                 set: { if !$0, active { library.nameRequest = nil } })
        ) {
            TextField("Name", text: $playlistName)
            Button("Save") {
                let name = playlistName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty, let request = library.nameRequest {
                    if let playlist = request.renaming {
                        library.renamePlaylist(playlist.id, to: name)
                    } else {
                        let id = library.createPlaylist(named: name, adding: request.adding)
                        if !request.addingAll.isEmpty { library.addToPlaylist(request.addingAll, to: id) }
                    }
                }
                library.nameRequest = nil
            }
            Button("Cancel", role: .cancel) { library.nameRequest = nil }
        }
        .onChange(of: library.nameRequest?.id, initial: true) {
            playlistName = library.nameRequest?.renaming?.name ?? library.nameRequest?.suggested ?? ""
        }
    }
}
