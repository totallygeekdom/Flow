import SwiftUI
import FlowCore

/// Which Shorts to show and which one to start on.
struct ShortsSelection: Hashable {
    let shorts: [Video]
    let index: Int
}

/// A vertical Shorts player like Flow on Android: one Short fills the
/// height, and you scroll or swipe up and down (or press ↑ ↓) to move
/// between them. Each Short loops, and leaving the page stops playback.
struct ShortsPlayerView: View {
    let selection: ShortsSelection

    @Environment(PlayerController.self) private var controller
    @State private var currentID: String?
    /// Keyboard focus, so ↑ ↓ and space reach this page without a click first.
    @FocusState private var isFocused: Bool

    init(selection: ShortsSelection) {
        self.selection = selection
        _currentID = State(initialValue: selection.shorts[safe: selection.index]?.id)
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(selection.shorts) { short in
                        ShortPage(video: short, isActive: short.id == currentID, size: geometry.size)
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
                arrowButton("chevron.up", help: "Previous Short (↑)") { move(by: -1) }
                arrowButton("chevron.down", help: "Next Short (↓)") { move(by: 1) }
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
            controller.isOnVideoPage = true
            controller.loopsCurrentVideo = true
        }
        .onDisappear {
            controller.loopsCurrentVideo = false
            controller.isOnVideoPage = false
            // Shorts don't continue in the mini player.
            controller.stop()
        }
    }

    private func playCurrent() async {
        guard let id = currentID, let short = selection.shorts.first(where: { $0.id == id }) else { return }
        await controller.play(short)
    }

    private func move(by offset: Int) {
        guard let index = selection.shorts.firstIndex(where: { $0.id == currentID }),
              let next = selection.shorts[safe: index + offset] else { return }
        withAnimation(.easeInOut(duration: 0.3)) { currentID = next.id }
        isFocused = true
    }

    private func arrowButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 44, height: 44)
                .glassBackground(in: Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .help(help)
    }
}

/// One Short: the video (or its thumbnail until it's the active one) in a
/// 9:16 frame, with its title and channel over the bottom.
private struct ShortPage: View {
    let video: Video
    let isActive: Bool
    let size: CGSize

    @Environment(PlayerController.self) private var controller

    var body: some View {
        let height = size.height - 32
        let width = height * 9 / 16
        ZStack(alignment: .bottomLeading) {
            if isActive {
                PlayerSurface(playerController: controller, ownsPictureInPicture: false)
            } else {
                AsyncImage(url: video.thumbnailURL) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    Color.black
                }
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
                    Text(video.channelName).font(.headline)
                }
                Text(video.title).font(.callout).lineLimit(3)
            }
            .foregroundStyle(.white)
            .shadow(radius: 4)
            .padding(16)
        }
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
