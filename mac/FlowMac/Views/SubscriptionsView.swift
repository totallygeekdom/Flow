import SwiftUI
import FlowCore

/// Android's Subscriptions screen as its tablet version lays it out: Quick access, the group
/// chips, the refresh status, the Shorts shelf and the feed.
struct SubscriptionsView: View {
    @Environment(\.isSwipeUnderlay) private var isSwipeUnderlay
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(DownloadManager.self) private var downloads
    @AppStorage("subsSearchOpensGlobal") private var searchOpensGlobal = false
    @State private var isManaging = false
    @State private var showsPosts = false
    /// Raised by Refresh in the Posts view, to fetch them again.
    @State private var postsReload = 0
    @State private var showsGroups = false
    /// The channel a new group is being named for.
    @State private var newGroupChannel: String?
    @State private var notedChannel: Channel?
    @AppStorage("channelNotesEnabled") private var channelNotesSetting = true
    @AppStorage("notesEnabled") private var personalNotes = true
    private var channelNotesEnabled: Bool { personalNotes && channelNotesSetting }

    private var model: SubscriptionsModel { library.subscriptions }
    private var state: SubscriptionsModel.State { library.subscriptions.state }

    var body: some View {
        Group {
            if library.data.subscriptions.isEmpty {
                ContentUnavailableView(
                    "No Subscriptions Yet",
                    systemImage: "play.square.stack",
                    description: Text("Subscribe to channels to see their latest videos here")
                )
            } else if isManaging {
                SubscriptionsManageView { isManaging = false }
            } else if showsPosts && state.showsPostsChip {
                SubscriptionPostsView(scope: state.postsScope, reload: postsReload) { header }
            } else {
                feed
            }
        }
        .navigationTitle("Subscriptions")
        .sheet(isPresented: $showsGroups) { SubscriptionGroupsSheet() }
        .sheet(item: $notedChannel) { ChannelNoteSheet(channel: $0) }
        .newGroupPrompt(for: $newGroupChannel, model: library.subscriptions)
        .toolbar {
            IconButton("Toggle View Mode", systemImage: state.isGrid ? "list.bullet" : "square.grid.2x2") {
                model.toggleViewMode()
            }
            IconButton(searchOpensGlobal ? "Search" : "Search Subscriptions", systemImage: "magnifyingglass") {
                if searchOpensGlobal { appState.selectedSection = .search } else { isManaging = true }
            }
            IconButton("Refresh", systemImage: "arrow.clockwise", shortcut: "⌘R") {
                if showsPosts && state.showsPostsChip {
                    model.forgetCachedPosts()
                    postsReload += 1
                } else {
                    model.refreshEverything()
                }
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(state.isLoading)
        }
        // Android checks for stale channels on opening, and every three minutes while you stay.
        .task(id: "\(state.refreshesWhenOpened) \(scenePhase == .active)") {
            guard !isSwipeUnderlay, scenePhase == .active else { return }
            await model.screenShown()
            while state.refreshesWhenOpened, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(180))
                if !Task.isCancelled { await model.screenShown() }
            }
        }
        .onChange(of: downloads.items.map(\.id), initial: true) { _, ids in model.setDownloaded(ids) }
        .onDisappear { model.screenHidden() }
    }

    private var feed: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    header.id("top")
                    if !state.failedChannelNames.isEmpty { errorCard }
                    refreshStatus
                    if state.showsShortsShelf && !state.shorts.isEmpty {
                        shortsShelf
                        Divider()
                    }
                    videos
                }
            }
            .overlay(alignment: .top) {
                if state.hasHeldVideos {
                    Button {
                        model.showNewVideos()
                        withAnimation { proxy.scrollTo("top", anchor: .top) }
                    } label: {
                        Label("New videos", systemImage: "arrow.up")
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .padding(.top, 8)
                    .clickable()
                }
            }
        }
    }

    // MARK: Quick access and groups

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quick access")
                .font(.headline)
                .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    let pinned = state.quickAccess.prefix(state.pinnedCount)
                    let others = state.quickAccess.dropFirst(state.pinnedCount)
                    ForEach(pinned) { quickAccessItem($0) }
                    if !pinned.isEmpty && !others.isEmpty {
                        Divider().frame(height: 56)
                    }
                    ForEach(others) { quickAccessItem($0) }
                    allItem
                }
                .padding(.horizontal)
            }
            Divider()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    if state.showsPostsChip {
                        chip("Posts", isSelected: showsPosts) { showsPosts.toggle() }
                        Divider().frame(height: 18)
                    }
                    if state.showsAllChip {
                        chip("All", isSelected: state.selectedChip == nil) { model.selectGroup(nil) }
                    }
                    ForEach(state.chips) { group in
                        chip(group.isUngrouped ? "Ungrouped" : group.name, isSelected: state.selectedChip == group.name) {
                            model.selectGroup(group.name)
                        }
                    }
                    IconButton("Manage Groups", systemImage: "pencil") { showsGroups = true }
                        .buttonStyle(.borderless)
                }
                .padding(.horizontal)
            }
        }
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private func quickAccessItem(_ item: SubscriptionsModel.ChannelItem) -> some View {
        Button {
            appState.path.append(item.channel)
        } label: {
            VStack(spacing: 6) {
                ChannelAvatar(channel: item.channel, size: 56)
                    .overlay(alignment: .topTrailing) {
                        if item.hasNewUploads {
                            Circle()
                                .fill(.tint)
                                .frame(width: 12, height: 12)
                                .accessibilityLabel("New uploads")
                        }
                    }
                Text(item.channel.name)
                    .font(.caption)
                    .lineLimit(1)
                    .frame(width: 72)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
        .help(item.channel.name)
        .contextMenu {
            Button(item.isPinned ? "Unpin" : "Pin to start") { model.togglePin(item.id) }
            NavigationLink("Open channel", value: item.channel)
            if channelNotesEnabled {
                Button(library.data.channelNotes[item.id] == nil ? "Add note" : "Edit note") { notedChannel = item.channel }
            }
            ChannelGroupMenu(channelId: item.id) { newGroupChannel = item.id }
        }
    }

    /// The end of the Quick access row: every channel, on the Manage page.
    private var allItem: some View {
        Button {
            isManaging = true
        } label: {
            VStack(spacing: 6) {
                Image(systemName: "square.grid.2x2")
                    .font(.title2)
                    .frame(width: 56, height: 56)
                    .background(.quaternary, in: Circle())
                Text("All")
                    .font(.caption)
                    .frame(width: 72)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
    }

    private func chip(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.callout)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: Capsule())
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        }
        .buttonStyle(.plain)
        .clickable()
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // MARK: Refresh

    private var errorCard: some View {
        let names = state.failedChannelNames
        let shown = names.prefix(3).joined(separator: ", ")
        let listed = names.count > 3 ? "\(shown) and \(names.count - 3) more" : shown
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(names.count == 1 ? "1 channel couldn't be loaded" : "\(names.count) channels couldn't be loaded")
                    .font(.headline)
                Text("Their latest videos are missing from this feed: \(listed)")
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Copy logs") { model.copyFailureReport() }
                    Button("Dismiss") { model.dismissFailedChannels() }
                    Button("Retry") { model.retryFailedChannels() }
                        .buttonStyle(.borderedProminent)
                }
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal)
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var refreshStatus: some View {
        if state.isLoading && state.totalChannels > 0 {
            VStack(alignment: .leading, spacing: 4) {
                ProgressView(value: Double(min(state.processedChannels, state.totalChannels)),
                             total: Double(state.totalChannels))
                Text(progressText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
        } else if let last = state.lastRefreshText {
            Text(lastRefreshText(last))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal)
                .padding(.vertical, 6)
        }
    }

    private var progressText: String {
        let channels = state.totalChannels == 1 ? "channel" : "channels"
        let count = "\(state.processedChannels) of \(state.totalChannels) \(channels)"
        return state.isChecking ? "Checking \(count) for Shorts and live" : "Refreshing \(count)"
    }

    private func lastRefreshText(_ last: String) -> String {
        let count = state.lastRefreshVideoCount
        guard state.showsVideoCount, count > 0 else { return "Last refreshed \(last)" }
        return "Last refreshed \(last) - \(count) \(count == 1 ? "video" : "videos") checked"
    }

    // MARK: Feed

    private var shortsShelf: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Shorts")
                .font(.title3.bold())
                .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(state.shorts) { short in
                        Button { play(short) } label: { ShortCard(video: short) }
                            .buttonStyle(.plain)
                            .contextMenu { VideoMenuItems(video: short) }
                    }
                }
                .padding(.horizontal)
            }
        }
        .padding(.vertical, 8)
    }

    private func play(_ short: Video) {
        let shelf = state.shorts
        Task {
            var queue = await model.shortsQueue(startingAt: short.id)
            if !queue.contains(where: { $0.id == short.id }) { queue = shelf }
            guard let index = queue.firstIndex(where: { $0.id == short.id }) else { return }
            appState.path.append(ShortsSelection(shorts: queue, index: index))
        }
    }

    @ViewBuilder
    private var videos: some View {
        if state.videos.isEmpty && state.isLoading {
            ProgressView("Loading your subscriptions…")
                .frame(maxWidth: .infinity)
                .padding(40)
        } else if state.isGrid {
            VideoGrid(videos: state.videos, badges: state.badges, onVisibility: { model.setVisible($0, $1) })
        } else {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(state.videos) { video in
                    NavigationLink(value: video) {
                        VideoRow(video: video, badge: state.badges[video.id], showsDate: true)
                    }
                    .buttonStyle(.plain)
                    .contextMenu { VideoMenuItems(video: video) }
                    .onAppear { model.setVisible(video.id, true) }
                    .onDisappear { model.setVisible(video.id, false) }
                }
            }
            .padding()
        }
    }
}
