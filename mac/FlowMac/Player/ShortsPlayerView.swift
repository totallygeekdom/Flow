import SwiftUI
import FlowCore

/// Which Shorts to show and which one to start on.
struct ShortsSelection: Hashable {
    let shorts: [Video]
    let index: Int
}

/// Where more Shorts come from when you near the end of the list. Only the Shorts feed has one.
struct ShortsSource {
    var continuation: String?
    var load: (String?) async throws -> (shorts: [Video], continuation: String?)
}

/// A vertical Shorts player like Flow on Android: one Short fills the
/// height, and you scroll or swipe up and down (or press ↑ ↓) to move
/// between them. Each Short loops, and leaving the page stops playback.
struct ShortsPlayerView: View {
    let selection: ShortsSelection

    @Environment(PlayerController.self) private var controller
    @Environment(LibraryModel.self) private var library
    @State private var shorts: [Video]
    @State private var source: ShortsSource?
    @State private var isLoadingMore = false
    /// Titles and channels looked up for Shorts that came without them, by id.
    @State private var details: [String: Video] = [:]
    @State private var currentID: String?
    @State private var pageID = UUID()
    /// Keyboard focus, so ↑ ↓ and space reach this page without a click first.
    @FocusState private var isFocused: Bool

    init(selection: ShortsSelection, source: ShortsSource? = nil) {
        self.selection = selection
        _shorts = State(initialValue: selection.shorts)
        _source = State(initialValue: source)
        _currentID = State(initialValue: selection.shorts[safe: selection.index]?.id)
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(shorts) { short in
                        ShortPage(video: details[short.id] ?? short, isActive: short.id == currentID, size: geometry.size)
                            .id(short.id)
                    }
                }
                .scrollTargetLayout()
            }
            // Snap to each Short's own top edge. `.paging` pages by the scroll
            // view's height, which includes the area under the toolbar, so pages
            // drifted and a strip of the previous Short showed at the top.
            .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
            .contentMargins(.vertical, 0, for: .scrollContent)
            .scrollPosition(id: $currentID)
            .scrollIndicators(.hidden)
        }
        .background(.black)
        .overlay(alignment: .trailing) {
            VStack(spacing: 12) {
                if let short = currentShort {
                    let liked = library.data.isLiked(short.id)
                    let saved = library.data.isSavedShort(short.id)
                    arrowButton(liked ? "hand.thumbsup.fill" : "hand.thumbsup", help: liked ? "Unlike" : "Like") { library.toggleLike(short, learns: false) }
                    arrowButton(saved ? "bookmark.fill" : "bookmark", help: saved ? "Remove from Saved Shorts" : "Save to Saved Shorts") { library.toggleSavedShort(short) }
                    Spacer().frame(height: 8)
                }
                arrowButton("chevron.up", help: "Previous Short", shortcut: "↑") { move(by: -1) }
                arrowButton("chevron.down", help: "Next Short", shortcut: "↓") { move(by: 1) }
            }
            .padding(.trailing, 20)
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { move(by: -1); return .handled }
        .onKeyPress(.downArrow) { move(by: 1); return .handled }
        .onKeyPress(.space) { controller.togglePlayPause(); return .handled }
        .navigationTitle("Shorts")
        .task(id: currentID) { await playCurrent() }
        .onAppear {
            isFocused = true
            controller.setPage(pageID, visible: true)
            controller.loopsCurrentVideo = true
        }
        .onDisappear {
            controller.loopsCurrentVideo = false
            controller.setPage(pageID, visible: false)
            // Shorts don't continue in the mini player. Another page may already be playing something else.
            if let id = controller.requestedID, shorts.contains(where: { $0.id == id }) { controller.stop() }
        }
    }

    private var currentShort: Video? {
        guard let id = currentID else { return nil }
        return details[id] ?? shorts.first { $0.id == id }
    }

    private func playCurrent() async {
        guard let id = currentID, let index = shorts.firstIndex(where: { $0.id == id }) else { return }
        let short = shorts[index]
        if short.title.isEmpty, details[id] == nil {
            Task { if let found = await SharedEngine.shortDetails(id: id) { details[id] = found } }
        }
        if index >= shorts.count - 3 { Task { await loadMore() } }
        await controller.play(details[id] ?? short)
    }

    /// Appends the next stretch of the feed, when there is a feed to page.
    private func loadMore() async {
        guard let source, source.continuation != nil, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await source.load(source.continuation)
            let known = Set(shorts.map(\.id))
            shorts += page.shorts.filter { !known.contains($0.id) }
            self.source?.continuation = page.continuation
        } catch {
            print("Shorts: next stretch failed: \(error)")
        }
    }

    private func move(by offset: Int) {
        guard let index = shorts.firstIndex(where: { $0.id == currentID }),
              let next = shorts[safe: index + offset] else { return }
        withAnimation(.easeInOut(duration: 0.3)) { currentID = next.id }
        isFocused = true
    }

    private func arrowButton(_ symbol: String, help: String, shortcut: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 44, height: 44)
                .glassBackground(in: Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .tooltip(help, shortcut: shortcut)
        .clickable()
    }
}

/// One Short: the video (or its thumbnail until it's the active one) in a
/// 9:16 frame, with its title and channel over the bottom.
private struct ShortPage: View {
    let video: Video
    let isActive: Bool
    let size: CGSize

    @Environment(PlayerController.self) private var controller

    private var poster: some View {
        AsyncImage(url: video.thumbnailURL) { image in
            image.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            Color.black
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }

    var body: some View {
        let height = size.height - 32
        let width = height * 9 / 16
        ZStack(alignment: .bottomLeading) {
            if isActive {
                PlayerSurface(playerController: controller, ownsPictureInPicture: false)
                // Black (the player's own background) stays over the player until frames are really
                // playing, so there's no flash of the previous Short or of a differently framed picture.
                if !controller.hasShownFrames { Color.black.transition(.opacity) }
            } else {
                poster
            }
            if isActive && controller.isLoading {
                ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if isActive && !controller.isPlaying && !controller.isLoading {
                Image(systemName: "play.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            VStack(alignment: .leading, spacing: 4) {
                if !video.channelName.isEmpty {
                    HStack(spacing: 8) {
                        VideoChannelAvatar(video: video, size: 28)
                        Text(video.channelName).font(.headline)
                    }
                }
                Text(video.title).font(.callout).lineLimit(3)
            }
            .foregroundStyle(.white)
            .shadow(radius: 4)
            .padding(16)
        }
        .animation(.easeOut(duration: 0.2), value: controller.hasShownFrames)
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .contentShape(Rectangle())
        .onTapGesture { if isActive { controller.togglePlayPause() } }
        .frame(width: size.width, height: size.height)
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

/// The Shorts section: YouTube's endless Shorts feed in the vertical player, like Flow's
/// Shorts tab on Android. More Shorts load as you near the end.
struct ShortsFeedView: View {
    @State private var first: (shorts: [Video], continuation: String?)?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let first {
                ShortsPlayerView(
                    selection: ShortsSelection(shorts: first.shorts, index: 0),
                    source: ShortsSource(continuation: first.continuation) { token in
                        try await SharedEngine.shortsFeed(continuation: token)
                    }
                )
            } else if let errorMessage {
                ContentUnavailableView {
                    Label("Couldn't Load Shorts", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(errorMessage)
                } actions: {
                    Button("Try Again") { Task { await load() } }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { await load() }
    }

    private func load() async {
        errorMessage = nil
        do {
            let page = try await SharedEngine.shortsFeed()
            if page.shorts.isEmpty { errorMessage = "YouTube sent no Shorts." } else { first = page }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
