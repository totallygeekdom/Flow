import AppKit
import SwiftUI

/// Slides a pushed page with a back swipe, over the plain window background.
///
/// This has to sit on each page itself: on macOS the navigation stack's pages are hosted
/// by AppKit, and an `.offset` around the whole stack changes nothing you can see.
///
/// Nothing draws the page you came from: photographing it on the way out (`cacheDisplay`)
/// laid out and rendered the whole page on every click, which froze the app for a moment.
struct SwipeBackPage: ViewModifier {
    /// A video page leaves as Android's player does: its video shrinks into the mini player.
    var isVideo = false

    @Environment(AppState.self) private var appState
    @Environment(\.pageLayer) private var layer
    /// How deep this page is in the stack.
    @State private var depth = 0

    func body(content: Content) -> some View {
        // Android: the page under the video is gone by 30% of the way and slides down a little.
        // With pages kept alive, the ones underneath stay put.
        let isTop = layer == nil || layer == appState.path.count
        let progress = isVideo && isTop ? appState.collapseProgress : 0
        let collapsing = isVideo && appState.collapseFrom != nil
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // A solid backdrop, only while sliding. The shadow goes on this rectangle alone:
            // put on the page, SwiftUI gives every picture and label a shadow of its own.
            .background {
                if appState.isSliding && !collapsing && isTop {
                    Rectangle()
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .shadow(color: .black.opacity(0.25), radius: 12)
                        .ignoresSafeArea()
                }
            }
            .opacity(1 - min(progress / 0.3, 1))
            .offset(x: collapsing || !isTop ? 0 : appState.swipeOffset, y: 27 * progress)
            // The page's own width, without the sidebar, is how far it has to slide.
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { appState.pageWidth = $0 }
            .onAppear {
                if depth == 0 { depth = layer ?? appState.path.count }
                appState.videoPages[depth] = isVideo
            }
            // The stack's own Back button would pop without the shrink, so video pages have this one.
            .navigationBarBackButtonHidden(isVideo || !isTop)
            .toolbar {
                if isVideo && isTop {
                    ToolbarItem(placement: .navigation) {
                        IconButton("Back", systemImage: "chevron.backward", shortcut: "⌘[") {
                            appState.completeBack()
                        }
                    }
                }
            }
    }
}
