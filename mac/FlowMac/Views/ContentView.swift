import SwiftUI
import FlowCore

/// The main window: a sidebar on the left and the selected section on the right.
///
/// `NavigationSplitView` gives us the standard Mac sidebar for free, including
/// the toggle button and the translucent sidebar material.
struct ContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(PlayerController.self) private var playerController
    @Environment(LibraryModel.self) private var library
    @Environment(DownloadManager.self) private var downloads
    @Environment(NotificationsModel.self) private var notifications
    @State private var playlistName = ""
    @State private var sidebarVisibility: NavigationSplitViewVisibility = .automatic

    var body: some View {
        // `@Bindable` lets us create two-way bindings ($...) into an @Observable object.
        @Bindable var appState = appState

        NavigationSplitView(columnVisibility: Binding(
            // Theater mode hides the sidebar on top of whatever you chose; leaving it restores your choice.
            get: { appState.isTheaterMode ? .detailOnly : sidebarVisibility },
            set: { newValue in
                if appState.isTheaterMode {
                    if newValue != .detailOnly {
                        appState.isTheaterMode = false
                        sidebarVisibility = newValue
                    }
                } else {
                    // The toolbar button and View > Hide Sidebar land here. This used to be dropped,
                    // so the sidebar could never be hidden.
                    sidebarVisibility = newValue
                }
            }
        )) {
            List(SidebarItem.allCases, selection: $appState.selectedSection) { item in
                Label(item.title, systemImage: item.systemImage)
                    .tag(item)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    // The list reports only a change of selection, so a second click is caught here.
                    .simultaneousGesture(TapGesture().onEnded {
                        if appState.selectedSection == item { appState.reselect(item) }
                    })
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            // Each section gets its own navigation stack, so clicking a video
            // pushes the video page and the back button returns to the list.
            NavigationStack(path: $appState.path) {
                Group {
                    switch appState.selectedSection {
                    case .home: HomeView()
                    case .explore: ExploreView()
                    case .shorts: ShortsFeedView()
                    case .subscriptions: SubscriptionsView()
                    case .search: SearchView()
                    case .library: LibraryView()
                    case nil: Text("Select a section")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                // The spacer gives the bell its own capsule of glass, apart from the page's buttons.
                .toolbar {
                    ToolbarSpacer(.fixed)
                    ToolbarItem { NotificationsButton() }
                }
                .navigationDestination(for: NotificationsRoute.self) { _ in
                    NotificationsView().modifier(SwipeBackPage())
                }
                .navigationDestination(for: Video.self) { video in
                    VideoDetailView(video: video).modifier(SwipeBackPage(reachesTitleBar: true))
                }
                .navigationDestination(for: Channel.self) { channel in
                    ChannelView(channel: channel).modifier(SwipeBackPage())
                }
                .navigationDestination(for: Playlist.self) { playlist in
                    PlaylistView(playlist: playlist).modifier(SwipeBackPage())
                }
                .navigationDestination(for: UserPlaylist.self) { playlist in
                    UserPlaylistView(list: .playlist(playlist.id)).modifier(SwipeBackPage())
                }
                .navigationDestination(for: HistoryPage.self) { _ in
                    HistoryView().modifier(SwipeBackPage())
                }
                .navigationDestination(for: LocalMediaPage.self) { _ in
                    LocalMediaView().modifier(SwipeBackPage())
                }
                .navigationDestination(for: RecapPage.self) { _ in
                    RecapView().modifier(SwipeBackPage())
                }
                .navigationDestination(for: NotesPage.self) { _ in
                    NotesView().modifier(SwipeBackPage())
                }
                .navigationDestination(for: WatchLaterPage.self) { _ in
                    UserPlaylistView(list: .watchLater).modifier(SwipeBackPage())
                }
                .navigationDestination(for: LikedVideosPage.self) { _ in
                    UserPlaylistView(list: .liked).modifier(SwipeBackPage())
                }
                .navigationDestination(for: PlaylistsPage.self) { _ in
                    PlaylistsView().modifier(SwipeBackPage())
                }
                .navigationDestination(for: SavedShortsPage.self) { _ in
                    SavedShortsView().modifier(SwipeBackPage())
                }
                .navigationDestination(for: ChannelPosts.self) { posts in
                    ChannelPostsView(channel: posts.channel).modifier(SwipeBackPage())
                }
                .navigationDestination(for: ExploreSeeAll.self) { seeAll in
                    ExploreSeeAllView(seeAll: seeAll).modifier(SwipeBackPage())
                }
                .navigationDestination(for: DownloadsPage.self) { _ in
                    DownloadsView().modifier(SwipeBackPage())
                }
                .navigationDestination(for: ShortsSelection.self) { selection in
                    ShortsPlayerView(selection: selection).modifier(SwipeBackPage())
                }
            }
            // Pages with little on them (empty or loading) must still fill the window, or the
            // stack shrinks to fit them and takes the mini player along.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // A new id resets the stack when you switch sections.
            .id(appState.selectedSection)
            .onChange(of: appState.selectedSection) { appState.path = NavigationPath() }
            .overlay {
                MiniPlayer()
            }
            .overlay { PlayerNoticeBanner() }
        }
        // Autoplay: swap the finished video's page for the next one, so Back
        // still returns to where you came from. In the mini player, just play it.
        .onChange(of: playerController.autoplayRequest) { _, next in
            guard let next else { return }
            playerController.autoplayRequest = nil
            if playerController.isOnVideoPage, !appState.path.isEmpty {
                appState.path.removeLast()
                appState.path.append(next)
            } else {
                Task { await playerController.play(next) }
            }
        }
        // A clicked macOS notification opens its video.
        .onChange(of: notifications.videoToOpen) { _, video in
            guard let video else { return }
            notifications.videoToOpen = nil
            appState.path.append(video)
        }
        // "Download new items in downloaded playlists", for your own lists.
        .onChange(of: library.data.userPlaylists) { _, lists in
            for list in lists { downloads.playlistChanged(id: list.id, videos: list.videos) }
        }
        .onChange(of: library.data.watchLater) { _, videos in downloads.playlistChanged(id: "Watch Later", videos: videos) }
        .onChange(of: library.data.liked) { _, videos in downloads.playlistChanged(id: "Liked Videos", videos: videos) }
        // The Download button's sheet, for whichever page asked.
        .sheet(item: Binding(
            get: { downloads.sheetVideo.flatMap { $0.id == downloads.panelHost ? nil : $0 } },
            set: { downloads.sheetVideo = $0 }
        )) { video in
            DownloadSheet(video: video)
        }
        // Details, from any video's right-click menu.
        .sheet(item: Binding(get: { library.detailsVideo }, set: { library.detailsVideo = $0 })) { video in
            VideoDetailsSheet(video: video)
        }
        .sheet(item: Binding(get: { library.collaboratorRequest }, set: { library.collaboratorRequest = $0 })) { request in
            CollaboratorSheet(request: request)
        }
        .sheet(item: Binding(get: { library.aiReportVideo }, set: { library.aiReportVideo = $0 })) { video in
            AiReportSheet(video: video)
        }
        .overlay(alignment: .bottom) { ActionToastView() }
        // Asks for a playlist's name when something sets `library.nameRequest`.
        .alert(
            library.nameRequest?.renaming == nil ? "New Playlist" : "Rename Playlist",
            isPresented: Binding(get: { library.nameRequest != nil }, set: { if !$0 { library.nameRequest = nil } })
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
        .onChange(of: library.nameRequest?.id) {
            playlistName = library.nameRequest?.renaming?.name ?? ""
        }
        // Two-finger swipe right and the mouse back button go back a page.
        .backGesture(appState)
    }
}

/// Slides a pushed page with a back swipe, with the page before it showing underneath.
///
/// This has to sit on each page itself: on macOS the navigation stack's pages are hosted
/// by AppKit, and an `.offset` around the whole stack changes nothing you can see.
private struct SwipeBackPage: ViewModifier {
    @Environment(AppState.self) private var appState
    /// Lets the page draw behind the title bar. Only the video page asks, for its glow.
    var reachesTitleBar = false

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Opaque only while sliding, so the page looks as usual otherwise.
            .background(appState.swipeOffset > 0 ? Color(nsColor: .windowBackgroundColor) : .clear)
            .shadow(color: .black.opacity(appState.swipeOffset > 0 ? 0.25 : 0), radius: 12)
            .offset(x: appState.swipeOffset)
            .background { PageUnderneath() }
            // Keeps the sliding page inside its column. `clipped()` also cut it off at the title
            // bar, so nothing (the video's glow) could ever show behind the bar.
            .mask { Rectangle().ignoresSafeArea(.container, edges: reachesTitleBar ? .top : []) }
    }
}

/// What shows while a back swipe slides the current page away: the section's own page
/// when you're one level in, which is the usual Home → video case. Deeper (or in
/// Search, whose results would start blank) it's just the window background.
private struct PageUnderneath: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        if appState.swipeOffset > 0 {
            ZStack {
                Color(nsColor: .windowBackgroundColor)
                if appState.path.count == 1 {
                    switch appState.selectedSection {
                    case .home: HomeView()
                    case .explore: ExploreView()
                    case .subscriptions: SubscriptionsView()
                    case .library: LibraryView()
                    default: EmptyView()
                    }
                }
            }
            .allowsHitTesting(false)
            .environment(\.isSwipeUnderlay, true)
        }
    }
}

#Preview {
    ContentView()
        .environment(AppState())
        .environment(LibraryModel())
        .environment(NotificationsModel(subscriptions: LibraryModel().subscriptions))
        .environment(PlayerController(library: LibraryModel()))
}
