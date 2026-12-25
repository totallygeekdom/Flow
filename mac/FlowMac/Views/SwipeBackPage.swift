import AppKit
import SwiftUI

/// Slides a pushed page with a back swipe, with the page before it showing underneath.
///
/// This has to sit on each page itself: on macOS the navigation stack's pages are hosted
/// by AppKit, and an `.offset` around the whole stack changes nothing you can see.
struct SwipeBackPage: ViewModifier {
    /// A video page leaves as Android's player does: its video shrinks into the mini player.
    var isVideo = false

    @Environment(AppState.self) private var appState
    /// How deep this page is in the stack.
    @State private var depth = 0

    func body(content: Content) -> some View {
        // Android: the page under the video is gone by 30% of the way and slides down a little.
        let progress = isVideo ? appState.collapseProgress : 0
        let collapsing = isVideo && appState.collapseFrom != nil
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // A solid backdrop, only while sliding. The shadow goes on this rectangle alone:
            // put on the page, SwiftUI gives every picture and label a shadow of its own.
            .background {
                if appState.isSliding && !collapsing {
                    Rectangle()
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .shadow(color: .black.opacity(0.25), radius: 12)
                        .ignoresSafeArea()
                }
            }
            .opacity(1 - min(progress / 0.3, 1))
            .offset(x: collapsing ? 0 : appState.swipeOffset, y: 27 * progress)
            .background { PageUnderneath() }
            // The page's own width, without the sidebar, is how far it has to slide.
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { appState.pageWidth = $0 }
            .onAppear {
                if depth == 0 { depth = appState.path.count }
                appState.videoPages[depth] = isVideo
            }
            // The stack's own Back button would pop without the shrink, so video pages have this one.
            .navigationBarBackButtonHidden(isVideo)
            .toolbar {
                if isVideo {
                    ToolbarItem(placement: .navigation) {
                        IconButton("Back", systemImage: "chevron.backward", shortcut: "⌘[") {
                            appState.completeBack()
                        }
                    }
                }
            }
    }
}

/// The page you came from, as it looked when you left it (see `PageSnapshots`).
private struct PageUnderneath: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        if appState.isSliding {
            Color(nsColor: .windowBackgroundColor)
                // At its own size: a window resized since then crops it rather than stretching it.
                .overlay(alignment: .topLeading) {
                    if let image = appState.pageBelow { Image(nsImage: image) }
                }
                .clipped()
                .ignoresSafeArea(.container, edges: .top)
                .allowsHitTesting(false)
        }
    }
}

/// Lies behind the navigation stack, the same size as its pages, to say which part of the
/// window a page's picture is cut from.
struct PageCamera: NSViewRepresentable {
    @Environment(AppState.self) private var appState

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        appState.snapshots.area = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
