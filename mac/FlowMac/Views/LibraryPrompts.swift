import FlowCore
import SwiftUI

/// The sheets and prompts a video's menus can ask for. Each tab's window and its full screen
/// window have them, and only the one in front shows them.
struct LibraryPrompts: ViewModifier {
    let tab: AppState
    /// False in the app's window while the full screen window is up, which presents them instead.
    let active: Bool
    @Environment(LibraryModel.self) private var library
    @Environment(DownloadManager.self) private var downloads
    @State private var playlistName = ""

    /// Only one window shows them: the front tab's, or its full screen window.
    private var isFront: Bool { active && AppTabs.shared.front === tab }

    /// The Download button's sheet, unless a video page is showing the choices itself.
    private var downloadSheet: Binding<Video?> {
        Binding(
            get: {
                guard isFront, let video = downloads.sheetVideo, video.id != downloads.panelHost else { return nil }
                return video
            },
            set: { if isFront { downloads.sheetVideo = $0 } }
        )
    }

    private func ifFront<Value>(_ path: ReferenceWritableKeyPath<LibraryModel, Value?>) -> Binding<Value?> {
        Binding(
            get: { isFront ? library[keyPath: path] : nil },
            set: { if isFront { library[keyPath: path] = $0 } }
        )
    }

    private var namePrompt: Binding<Bool> {
        Binding(
            get: { isFront && library.nameRequest != nil },
            set: { if !$0, isFront { library.nameRequest = nil } }
        )
    }

    func body(content: Content) -> some View {
        naming(sheets(content))
    }

    private func sheets(_ content: Content) -> some View {
        content
            .modifier(PlayOnConsent(active: isFront))
            .sheet(item: downloadSheet) { video in
                DownloadSheet(video: video)
            }
            // This tab's own, from its player or Settings.
            .sheet(isPresented: Binding(get: { active && tab.showsEqualizer }, set: { if active { tab.showsEqualizer = $0 } })) {
                EqualizerSheet(twoPane: true)
            }
            // Details, from any video's right-click menu.
            .sheet(item: ifFront(\.detailsVideo)) { video in
                VideoDetailsSheet(video: video)
            }
            .sheet(item: ifFront(\.collaboratorRequest)) { request in
                CollaboratorSheet(request: request)
            }
            .sheet(item: ifFront(\.aiReportVideo)) { video in
                AiReportSheet(video: video)
            }
            .sheet(item: ifFront(\.noteChannel)) { channel in
                ChannelNoteSheet(channel: channel)
            }
            .newGroupPrompt(for: ifFront(\.newGroupChannel), model: library.subscriptions)
    }

    /// Asks for a playlist's name when something sets `library.nameRequest`.
    private func naming(_ content: some View) -> some View {
        content
            .alert(
                library.nameRequest?.renaming == nil ? "New Playlist" : "Rename Playlist",
                isPresented: namePrompt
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
