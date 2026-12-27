import Foundation
import FlowCore
import Foundation

extension AppState {
    /// The search button on Shorts. Android opens search there on an empty query, for Shorts only.
    @MainActor
    func searchShorts() {
        search.begin(.shorts)
        openSearch()
        // After the new page is up, as changing pages takes the cursor out of the field.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.focusSearch() }
    }

    /// Runs typed text as a search, or opens it when it's a YouTube link. A search shows the results
    /// page; a link opens its own page over whatever you're on.
    @MainActor
    func submitSearch(_ raw: String, filter: QueryFilter? = nil, library: LibraryModel) async {
        let text = raw.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        switch await SharedEngine.submission(text) {
        case .search(let query):
            openSearch()
            searchText = query
            search.submit(query, filter: filter, library: library)
        case .video(let id, let isShort):
            var video = (try? await SharedEngine.player(videoId: id))?.video ?? Video(id: id, title: "", channelName: "")
            video.isShort = isShort
            if isShort, !ShortsPlayerChoice.isDisabled {
                path.append(ShortsSelection(shorts: [video], index: 0))
            } else {
                open(video)
            }
        case .playlist(let id):
            path.append(Playlist(id: id, title: "Playlist"))
        case .channel(let id):
            path.append(Channel(id: id, name: ""))
        case .unsupported:
            search.notice = "Flow can't open this kind of link"
        }
    }
}
