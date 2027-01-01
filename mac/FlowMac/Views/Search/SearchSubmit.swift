import Foundation
import FlowCore

extension AppState {
    /// What was typed or picked in the field on Shorts: the results page, Shorts only unless a
    /// recent search brings filters of its own, as on Android. The sidebar's field is left as it
    /// is. A pasted link opens as it does there.
    @MainActor
    func searchShorts(_ text: String, filter: QueryFilter? = nil, library: LibraryModel) async {
        guard case .search(let query) = await SharedEngine.submission(text) else {
            return await submitSearch(text, library: library)
        }
        openSearch()
        search.submitShorts(query, filter: filter, library: library)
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
