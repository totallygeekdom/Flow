import SwiftUI
import FlowCore

/// A main window or tab: a sidebar on the left and the selected section on the right.
///
/// `NavigationSplitView` gives us the standard Mac sidebar for free, including
/// the toggle button and the translucent sidebar material.
struct ContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(PlayerController.self) private var playerController
    @Environment(LibraryModel.self) private var library
    @Environment(DownloadManager.self) private var downloads
    @Environment(NotificationsModel.self) private var notifications
    /// The detail column's size, for what floats over it.
    @State private var detailSize = CGSize.zero
    /// Settings > Appearance > Notifications button (Android's default: on).
    @AppStorage("showNotificationsInTopBar") private var showsBell = true
    @State private var sidebarVisibility: NavigationSplitViewVisibility = .automatic

    var body: some View {
        // `@Bindable` lets us create two-way bindings ($...) into an @Observable object.
        @Bindable var appState = appState

        NavigationSplitView(columnVisibility: columnVisibility) {
            // Search has no row: it's the field above. While it's open, no row is picked.
            List(SidebarItem.allCases.filter { $0 != .search }, selection: Binding(
                get: { appState.selectedSection == .search ? nil : appState.selectedSection },
                set: { if let section = $0 { appState.selectedSection = section } }
            )) { item in
                Label(item.title, systemImage: item.systemImage)
                    .tag(item)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    // The list reports only a change of selection, so a second click is caught here.
                    .simultaneousGesture(TapGesture().onEnded {
                        if appState.selectedSection == item { appState.reselect(item) }
                    })
            }
            .safeAreaInset(edge: .top, spacing: 0) { SidebarSearchField() }
            // The full screen video's toolbar has only its own items.
            .toolbar(removing: appState.isVideoFullscreen ? .sidebarToggle : nil)
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            // Each section gets its own navigation stack, so clicking a video
            // pushes the video page and the back button returns to the list.
            NavigationStack(path: $appState.path) {
                sectionPage
                    .covered { appState.coveringTitle }
                    .modifier(MainDestinations())
            }
            // Pages with little on them (empty or loading) must still fill the window, or the
            // stack shrinks to fit them and takes the mini player along.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // A new id resets the stack when you switch sections.
            .id(appState.selectedSection)
            .onChange(of: appState.selectedSection) {
                appState.dismissVideo()
                appState.path = NavigationPath()
            }
            // A page was opened from the video's page, or from a menu: the video makes way.
            .onChange(of: appState.path) { appState.dismissVideo() }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { detailSize = $0 }
        }
        .overDetail(detailSize) {
            // A clear base, so these stay in place while the mini player shows nothing.
            Color.clear
                .allowsHitTesting(false)
                // A video page's picture on its way to the mini player, and where it starts from.
                .background { CollapseAnchor() }
                // Out here rather than on the stack, which takes its background out of the window
                // once a page is pushed.
                .background { SearchFieldCover(covered: appState.coveringTitle != nil) }
                .overlay { VideoLayer() }
                .overlay { CollapsingVideo() }
                .overlay {
                    MiniPlayer()
                        .opacity(appState.hidesMiniPlayer ? 0 : 1)
                        .allowsHitTesting(!appState.hidesMiniPlayer)
                }
                .overlay { PlayerNoticeBanner() }
        }
        .onChange(of: appState.searchFocusRequest) { sidebarVisibility = .all }
        // Autoplay: swap the finished video's page for the next one, so Back
        // still returns to where you came from. In the mini player, just play it.
        .onChange(of: playerController.autoplayRequest) { _, next in
            guard let next, AppTabs.shared.playbackTab === appState else { return }
            playerController.autoplayRequest = nil
            if playerController.isOnVideoPage, appState.openedVideo != nil {
                appState.replaceOpenedVideo(next)
            } else {
                Task { await playerController.play(next) }
            }
        }
        // A clicked macOS notification opens its video.
        .onChange(of: notifications.videoToOpen) { _, video in
            guard let video, isFront else { return }
            notifications.videoToOpen = nil
            appState.open(video)
        }
        .modifier(PlaylistDownloads(tab: appState))
        .modifier(SharedPopups(tab: appState))
        // Full screen is dark even in a light app, menus and pop-ups included. It has to be asked
        // of SwiftUI: an appearance set on the window directly is put back within a frame or two.
        .preferredColorScheme(appState.isVideoFullscreen ? .dark : nil)
        // Two-finger swipe right and the mouse back button go back a page.
        .backGesture(appState)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) { note in
            // This window, or another tab of it.
            guard let window = appState.videoWindow, let left = note.object as? NSWindow,
                  left === window || window.tabbedWindows?.contains(left) == true else { return }
            appState.windowLeftFullscreen()
        }
    }

    private var isFront: Bool { AppTabs.shared.front === appState }

    private var columnVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            // Theater mode hides the sidebar on top of whatever you chose; leaving it restores your choice.
            get: { appState.isTheaterMode || appState.isVideoFullscreen ? .detailOnly : sidebarVisibility },
            set: { newValue in
                if appState.isTheaterMode || appState.isVideoFullscreen {
                    if newValue != .detailOnly {
                        appState.setVideoFullscreen(false)
                        appState.isTheaterMode = false
                        sidebarVisibility = newValue
                    }
                } else {
                    // The toolbar button and View > Hide Sidebar land here. This used to be dropped,
                    // so the sidebar could never be hidden.
                    sidebarVisibility = newValue
                }
            }
        )
    }

    /// The chosen section's first page.
    private var sectionPage: some View {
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
        .pageToolbar {
            if showsBell {
                ToolbarSpacer(.fixed)
                ToolbarItem { NotificationsButton() }
            }
        }
    }
}

/// "Download new items in downloaded playlists", for your own lists. Passed on by the front tab
/// only, not once by every tab.
private struct PlaylistDownloads: ViewModifier {
    let tab: AppState
    @Environment(LibraryModel.self) private var library
    @Environment(DownloadManager.self) private var downloads

    private var isFront: Bool { AppTabs.shared.front === tab }

    func body(content: Content) -> some View {
        content
            .onChange(of: library.data.userPlaylists) { _, lists in
                guard isFront else { return }
                for list in lists { downloads.playlistChanged(id: list.id, videos: list.videos) }
            }
            .onChange(of: library.data.watchLater) { _, videos in
                if isFront { downloads.playlistChanged(id: "Watch Later", videos: videos) }
            }
            .onChange(of: library.data.liked) { _, videos in
                if isFront { downloads.playlistChanged(id: "Liked Videos", videos: videos) }
            }
    }
}

/// The sheets, toast and name prompt for things the whole app shares. Each appears only in the
/// front tab, not once in every tab.
///
/// Kept in pieces with named bindings: as one chain in `ContentView`, the compiler gave up.
private struct SharedPopups: ViewModifier {
    let tab: AppState
    @Environment(LibraryModel.self) private var library
    @Environment(DownloadManager.self) private var downloads
    @State private var playlistName = ""

    private var isFront: Bool { AppTabs.shared.front === tab }

    /// The Download button's sheet, unless a video page is showing the choices itself.
    private var downloadSheet: Binding<Video?> {
        Binding(
            get: {
                guard isFront, let video = downloads.sheetVideo, video.id != downloads.panelHost else { return nil }
                return video
            },
            set: { downloads.sheetVideo = $0 }
        )
    }

    private func ifFront<Value>(_ path: ReferenceWritableKeyPath<LibraryModel, Value?>) -> Binding<Value?> {
        Binding(
            get: { isFront ? library[keyPath: path] : nil },
            set: { library[keyPath: path] = $0 }
        )
    }

    private var namePrompt: Binding<Bool> {
        Binding(
            get: { isFront && library.nameRequest != nil },
            set: { if !$0 { library.nameRequest = nil } }
        )
    }

    func body(content: Content) -> some View {
        naming(sheets(content))
    }

    private func sheets(_ content: Content) -> some View {
        content
            .sheet(item: downloadSheet) { video in
                DownloadSheet(video: video)
            }
            // This tab's own, from its player or Settings.
            .sheet(isPresented: Binding(get: { tab.showsEqualizer }, set: { tab.showsEqualizer = $0 })) {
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
            .overlay(alignment: .bottom) { ActionToastView() }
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
            .onChange(of: library.nameRequest?.id) {
                playlistName = library.nameRequest?.renaming?.name ?? ""
            }
    }
}

/// Every kind of page that can be opened in the main window.
private struct MainDestinations: ViewModifier {
    func body(content: Content) -> some View {
        content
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
}

#Preview {
    ContentView()
        .environment(AppState())
        .environment(LibraryModel())
        .environment(NotificationsModel(subscriptions: LibraryModel().subscriptions))
        .environment(PlayerController(library: LibraryModel()))
}
