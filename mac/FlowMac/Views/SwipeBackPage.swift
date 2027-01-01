import AppKit
import SwiftUI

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
    @Environment(\.isPageHidden) private var isPageHidden
    let active: Bool
    let close: () -> Void
    let behind: () -> Behind
    @State private var id = UUID()

    func body(content: Content) -> some View {
        // A swipe belongs to whatever is on top: not to this under a video or another page.
        let sliding = active && appState.isSliding && !isPageHidden && appState.openedVideo == nil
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
            .onAppear { if active { appState.showInnerPage(id, close: close) } }
            .onDisappear { appState.hideInnerPage(id) }
            .onChange(of: active) {
                if active { appState.showInnerPage(id, close: close) } else { appState.hideInnerPage(id) }
            }
    }
}
