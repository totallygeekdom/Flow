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
                        if !appState.isLeavingVideo {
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
