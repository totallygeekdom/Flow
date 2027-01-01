import AppKit
import SwiftUI

/// Slides a pushed page with a back swipe, over the plain window background.
///
/// This has to sit on each page itself: on macOS the navigation stack's pages are hosted
/// by AppKit, and an `.offset` around the whole stack changes nothing you can see.
///
/// Nothing draws the page you came from: photographing it on the way out (`cacheDisplay`)
/// laid out and rendered the whole page on every click, which froze the app for a moment.
/// The video's page isn't pushed at all (`VideoLayer`), so there the page behind is the real one.
struct SwipeBackPage: ViewModifier {
    @Environment(AppState.self) private var appState

    func body(content: Content) -> some View {
        // With a video over it, a swipe is the video's.
        let covered = appState.openedVideo != nil
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // A solid backdrop, only while sliding. The shadow goes on this rectangle alone:
            // put on the page, SwiftUI gives every picture and label a shadow of its own.
            .background {
                if appState.isSliding && !covered {
                    Rectangle()
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .shadow(color: .black.opacity(0.25), radius: 12)
                        .ignoresSafeArea()
                }
            }
            .offset(x: covered ? 0 : appState.swipeOffset)
            // The video brings its own Back button.
            .navigationBarBackButtonHidden(appState.coveringTitle != nil)
            // And the title bar; see CoveredPage.
            .covered { appState.coveringTitle }
            // The page's own width, without the sidebar, is how far it has to slide.
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { appState.pageWidth = $0 }
    }
}

extension View {
    /// For a view that takes a page's place without being pushed, while it has a Back button of
    /// its own: the back swipe, ⌘[ and the mouse button close it too, with `behind`, what Back
    /// returns to, showing as you swipe.
    func backWithin<Behind: View>(active: Bool = true, close: @escaping () -> Void,
                                  @ViewBuilder behind: @escaping () -> Behind) -> some View {
        modifier(BackWithin(active: active, close: close, behind: behind))
    }
}

private struct BackWithin<Behind: View>: ViewModifier {
    @Environment(AppState.self) private var appState
    let active: Bool
    let close: () -> Void
    let behind: () -> Behind
    @State private var id = UUID()

    func body(content: Content) -> some View {
        // With a video over it, a swipe is the video's.
        let sliding = active && appState.isSliding && appState.openedVideo == nil
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if sliding {
                    Rectangle()
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .shadow(color: .black.opacity(0.25), radius: 12)
                        .ignoresSafeArea()
                }
            }
            .offset(x: sliding ? appState.swipeOffset : 0)
            // Behind the offset, so it stays put while the view above slides off it.
            .background {
                if sliding { behind().allowsHitTesting(false) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { if active { appState.pageWidth = $0 } }
            .onAppear { if active { appState.showInnerPage(id, close: close) } }
            .onDisappear { appState.hideInnerPage(id) }
            .onChange(of: active) {
                if active { appState.showInnerPage(id, close: close) } else { appState.hideInnerPage(id) }
            }
    }
}
