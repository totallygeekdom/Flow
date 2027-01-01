import SwiftUI
import FlowCore

/// "Play Next" and "Add to Queue", for any video's right-click menu.
struct QueueMenuItems: View {
    let video: Video
    @Environment(PlayerController.self) private var controller
    @Environment(LibraryModel.self) private var library

    var body: some View {
        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
            controller.addToQueueNext(video)
            library.announce("Will play next")
        }
        Button("Add to Queue", systemImage: "text.badge.plus") {
            controller.addToQueue(video)
            library.announce("Added to queue")
        }
    }
}

/// The queue in the video page's side column. Folded, it says what plays next.
struct QueueColumn: View {
    var height: CGFloat
    @Environment(PlayerController.self) private var controller
    @AppStorage("videoQueueOpen") private var isOpen = true

    var body: some View {
        if controller.queue.isVisible {
            Group {
                if isOpen {
                    QueuePanel(onCollapse: { isOpen = false }, columnHeight: height)
                } else {
                    folded
                }
            }
            .panelSurface()
        }
    }

    private var folded: some View {
        let queue = controller.queue
        return Button { isOpen = true } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(nextLine).font(.caption.weight(.semibold)).foregroundStyle(.tint)
                    Text(queue.nextShown?.title ?? "Playlist queue").font(.callout.weight(.semibold)).lineLimit(1)
                    if let title = queue.title, !title.isEmpty {
                        Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clickable()
        .tooltip("Show queue")
    }

    private var nextLine: String {
        guard let index = controller.queue.nextShownIndex else { return "Next" }
        return "Next · \(index + 1) / \(controller.queue.videos.count)"
    }
}

/// The queue: shuffle, repeat, and the videos in the order they'll play. Drag to reorder,
/// swipe left or right-click to remove.
struct QueuePanel: View {
    @Environment(PlayerController.self) private var controller
    @Environment(LibraryModel.self) private var library
    /// Set when the panel sits in the video page's side column; closing folds it up.
    var onCollapse: (() -> Void)?
    var columnHeight: CGFloat = 400

    private struct Row: Identifiable {
        /// Survives removals and moves: a queue can hold the same video twice.
        let id: String
        let index: Int
        let video: Video
    }

    private var rows: [Row] {
        var seen: [String: Int] = [:]
        return controller.queue.videos.enumerated().map { index, video in
            let occurrence = seen[video.id, default: 0]
            seen[video.id] = occurrence + 1
            return Row(id: "\(video.id)#\(occurrence)", index: index, video: video)
        }
    }

    var body: some View {
        let queue = controller.queue
        let rows = self.rows
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(queue.title ?? "Playlist queue").font(.headline).lineLimit(1)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                saveQueueMenu
                IconButton("Shuffle", systemImage: "shuffle") { queue.setShuffled(!queue.isShuffled) }
                    .foregroundStyle(queue.isShuffled ? Color.accentColor : .primary)
                IconButton(repeatLabel, systemImage: controller.repeatMode == .one ? "repeat.1" : "repeat") {
                    controller.cycleRepeatMode()
                }
                .foregroundStyle(controller.repeatMode == .off ? Color.primary : .accentColor)
                if let onCollapse {
                    IconButton("Close queue", systemImage: "xmark", action: onCollapse)
                }
            }
            .buttonStyle(.borderless)
            .padding(12)
            Divider()
            ScrollViewReader { proxy in
                List {
                    ForEach(rows) { row in
                        Button { controller.playQueueVideo(at: row.index) } label: { rowContent(row) }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing) {
                                if row.index != queue.currentIndex {
                                    Button("Remove", systemImage: "trash", role: .destructive) {
                                        controller.removeFromQueue(at: row.index)
                                    }
                                }
                            }
                            .contextMenu {
                                if row.index > 0 {
                                    Button("Move Up") { queue.move(from: row.index, to: row.index - 1) }
                                }
                                if row.index < rows.count - 1 {
                                    Button("Move Down") { queue.move(from: row.index, to: row.index + 1) }
                                }
                                if row.index != queue.currentIndex {
                                    Button("Remove from Queue", role: .destructive) { controller.removeFromQueue(at: row.index) }
                                }
                                Divider()
                                Menu("Save to Playlist") { SaveMenuItems(video: row.video) }
                            }
                    }
                    .onMove { source, destination in
                        guard let from = source.first else { return }
                        // SwiftUI gives the slot before which to drop; the queue wants the final position.
                        queue.move(from: from, to: destination > from ? destination - 1 : destination)
                    }
                }
                // Show the current video with the two before it still in view.
                .scrollContentBackground(onCollapse == nil ? .automatic : .hidden)
                .onAppear { scroll(proxy, rows: rows) }
                .onChange(of: queue.currentIndex) { withAnimation { scroll(proxy, rows: self.rows) } }
            }
        }
        .frame(width: onCollapse == nil ? 420 : nil, height: onCollapse == nil ? 460 : columnHeight)
    }

    /// Android's "Save queue to a playlist": every YouTube video in the queue, once each.
    @ViewBuilder
    private var saveQueueMenu: some View {
        let videos = savable
        if !videos.isEmpty {
            Menu {
                ForEach(library.data.userPlaylists) { playlist in
                    Button(playlist.name) {
                        library.addToPlaylist(videos, to: playlist.id)
                        library.announce("Added to playlist")
                    }
                }
                if !library.data.userPlaylists.isEmpty { Divider() }
                Button("New Playlist…") {
                    library.nameRequest = PlaylistNameRequest(addingAll: videos, suggested: controller.queue.title ?? "")
                }
            } label: {
                Image(systemName: "text.badge.plus")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .tooltip("Save queue to a playlist")
            .clickable()
        }
    }

    private var savable: [Video] {
        let ids = Set(WatchVideosLink.youTubeIds(controller.queue.videos.map(\.id)))
        var seen = Set<String>()
        return controller.queue.videos.filter { ids.contains($0.id) && seen.insert($0.id).inserted }
    }

    private func scroll(_ proxy: ScrollViewProxy, rows: [Row]) {
        let target = max(controller.queue.currentIndex - 2, 0)
        if rows.indices.contains(target) { proxy.scrollTo(rows[target].id, anchor: .top) }
    }

    private func rowContent(_ row: Row) -> some View {
        let isPlaying = row.index == controller.queue.currentIndex
        return HStack(spacing: 10) {
            QueueThumbnail(video: row.video, width: 96)
                .overlay(alignment: .topLeading) {
                    if isPlaying {
                        Image(systemName: "waveform")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(4)
                            .background(.tint, in: RoundedRectangle(cornerRadius: 4))
                            .padding(4)
                            .accessibilityLabel("Now playing")
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(row.video.title)
                    .font(.callout.weight(isPlaying ? .semibold : .medium))
                    .foregroundStyle(row.index < controller.queue.currentIndex ? .secondary : .primary)
                    .lineLimit(2)
                Text(row.video.channelName).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    /// "3 / 12 · 1 hr 5 min after this", as Android's queue sheet has it.
    private var subtitle: String {
        let queue = controller.queue
        let position = "\(queue.currentIndex + 1) / \(queue.videos.count)"
        let seconds = Int(queue.videos.dropFirst(queue.currentIndex + 1).reduce(0) { $0 + max($1.duration ?? 0, 0) })
        let hours = seconds / 3600
        let minutes = seconds % 3600 / 60
        if hours > 0 { return "\(position) · \(hours) hr \(minutes) min after this" }
        if minutes > 0 { return "\(position) · \(minutes) min after this" }
        return position
    }

    private var repeatLabel: String {
        switch controller.repeatMode {
        case .off: "Repeat off"
        case .all: "Repeat all"
        case .one: "Repeat one"
        }
    }
}

private struct QueueThumbnail: View {
    let video: Video
    let width: CGFloat

    var body: some View {
        AsyncImage(url: video.thumbnailURL) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Rectangle().fill(.quaternary)
        }
        .frame(width: width, height: width * 9 / 16)
        .thumbnailShape(Design.rowThumbnailRadius)
    }
}

/// "Added to queue" and the like, at the bottom of the window.
struct PlayerNoticeBanner: View {
    @Environment(PlayerController.self) private var controller

    var body: some View {
        VStack {
            Spacer()
            if let notice = controller.notice {
                HStack(spacing: 14) {
                    Text(notice.text)
                    if let undo = notice.undo {
                        Button("Undo") {
                            undo()
                            controller.notice = nil
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .font(.callout)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassBackground(in: Capsule())
                .padding(.bottom, 20)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: controller.notice?.id)
    }
}
