import FlowCore
import SwiftUI

extension EnvironmentValues {
    /// True inside the video's page, which lies over the navigation stack rather than in it.
    @Entry var isOverStack = false
}

/// The video's page, laid over the pages as Android's player is: what you were looking at stays
/// where it was, and can be seen while you swipe the video away.
struct VideoLayer: View {
    @Environment(AppState.self) private var appState
    @Environment(PlayerController.self) private var controller

    var body: some View {
        ZStack {
            if let video = appState.openedVideo {
                // Android: the page is gone by 30% of the way and slides down a little.
                let progress = appState.collapseProgress
                let collapsing = appState.collapseFrom != nil
                VideoDetailView(video: video)
                    .environment(\.isOverStack, true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background {
                        Rectangle()
                            .fill(Color(nsColor: .windowBackgroundColor))
                            .shadow(color: .black.opacity(appState.isSliding && !collapsing ? 0.25 : 0), radius: 12)
                            .ignoresSafeArea()
                    }
                    .opacity(1 - min(progress / 0.3, 1))
                    .offset(x: collapsing ? 0 : appState.swipeOffset, y: AppState.pageDrop * progress)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { appState.pageWidth = $0 }
                    .allowsHitTesting(!appState.isFinishingBack)
                    .toolbar {
                        if appState.isVideoFullscreen {
                            ToolbarItem(placement: .navigation) {
                                IconButton("Exit Full Screen", systemImage: "arrow.down.right.and.arrow.up.left",
                                           shortcut: "Esc") {
                                    appState.setVideoFullscreen(false, animated: true)
                                }
                                .onHover { appState.pointerOnFullScreenTitle = $0 }
                            }
                            ToolbarItem(placement: .navigation) {
                                FullScreenTitle(title: appState.videoTitle,
                                                channel: controller.info?.video.channelName ?? "",
                                                hovered: { appState.pointerOnFullScreenTitle = $0 })
                            }
                            .sharedBackgroundVisibility(.hidden)
                        } else if !appState.isLeavingVideo {
                            ToolbarItem(placement: .navigation) {
                                IconButton("Back", systemImage: "chevron.backward", shortcut: "⌘[") {
                                    appState.completeBack()
                                }
                            }
                        }
                    }
                    // Each video opened gets a fresh page. Autoplay keeps the one you're on.
                    .id(appState.videoKey)
            }
        }
    }
}

/// The title and channel beside the full screen exit button. Two lines of our own, as the
/// window's title has no room for the channel.
private struct FullScreenTitle: View {
    let title: String
    let channel: String
    let hovered: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.headline)
            if !channel.isEmpty {
                Text(channel).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        // Readable over a white picture too.
        .shadow(color: .black.opacity(0.9), radius: 3)
        .frame(maxWidth: 560, alignment: .leading)
        .padding(.leading, 6)
        .onHover { hovered($0) }
        .onDisappear { hovered(false) }
    }
}

/// The video page's see-through title bar. It's the window's own, so hiding its background also
/// takes away the blur of the page underneath: only do that while the video's page is what you see,
/// not while it's shrinking away (or still on its way in), or the blur pops in afterwards.
struct SeeThroughTitleBar: ViewModifier {
    @Environment(AppState.self) private var appState

    func body(content: Content) -> some View {
        // Android's page is gone by 30% of the way.
        let gone = appState.isLeavingVideo || appState.collapseProgress >= 0.3
        content.toolbarBackgroundVisibility(gone ? .automatic : .hidden, for: .windowToolbar)
    }
}

/// Keeps the page's own controls and finished picture out of sight while the moving picture
/// stands in for the player, and fades them back as it lands.
struct AsideWhileMoving: ViewModifier {
    enum Part { case picture, controls }
    @Environment(AppState.self) private var appState
    let part: Part

    func body(content: Content) -> some View {
        let moving = appState.collapseFrom != nil && appState.copyOpacity > 0
            && (part == .controls || appState.isCopyReady)
        content
            .opacity(moving ? 0 : 1)
            .animation(.easeOut(duration: 0.15), value: moving)
    }
}
