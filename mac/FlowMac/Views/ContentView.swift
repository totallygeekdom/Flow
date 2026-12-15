import SwiftUI
import FlowCore

/// The main window: a sidebar on the left and the selected section on the right.
///
/// `NavigationSplitView` gives us the standard Mac sidebar for free, including
/// the toggle button and the translucent sidebar material.
struct ContentView: View {
    @Environment(AppState.self) private var appState
    @Environment(PlayerController.self) private var playerController

    var body: some View {
        // `@Bindable` lets us create two-way bindings ($...) into an @Observable object.
        @Bindable var appState = appState

        NavigationSplitView(columnVisibility: Binding(
            get: { appState.isTheaterMode ? .detailOnly : .automatic },
            set: { if $0 != .detailOnly { appState.isTheaterMode = false } }
        )) {
            List(SidebarItem.allCases, selection: $appState.selectedSection) { item in
                Label(item.title, systemImage: item.systemImage)
                    .tag(item)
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
                .navigationDestination(for: Video.self) { video in
                    VideoDetailView(video: video)
                }
                .navigationDestination(for: Channel.self) { channel in
                    ChannelView(channel: channel)
                }
                .navigationDestination(for: Playlist.self) { playlist in
                    PlaylistView(playlist: playlist)
                }
                .navigationDestination(for: ChannelPosts.self) { posts in
                    ChannelPostsView(channel: posts.channel)
                }
                .navigationDestination(for: ExploreSeeAll.self) { seeAll in
                    ExploreSeeAllView(seeAll: seeAll)
                }
                .navigationDestination(for: ShortsSelection.self) { selection in
                    ShortsPlayerView(selection: selection)
                }
            }
            // A new id resets the stack when you switch sections.
            .id(appState.selectedSection)
            .onChange(of: appState.selectedSection) { appState.path = NavigationPath() }
            .overlay(alignment: .bottomTrailing) {
                MiniPlayer()
                    .padding(16)
            }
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
        // Two-finger swipe right and the mouse back button go back a page.
        .backGesture(appState)
    }
}

#Preview {
    ContentView()
        .environment(AppState())
        .environment(LibraryModel())
        .environment(PlayerController(library: LibraryModel()))
}
