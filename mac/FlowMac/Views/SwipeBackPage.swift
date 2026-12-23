import AppKit
import SwiftUI

/// Slides a pushed page with a back swipe, with the page before it showing underneath.
///
/// This has to sit on each page itself: on macOS the navigation stack's pages are hosted
/// by AppKit, and an `.offset` around the whole stack changes nothing you can see.
struct SwipeBackPage: ViewModifier {
    @Environment(AppState.self) private var appState

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // A solid backdrop, only while sliding. The shadow goes on this rectangle alone:
            // put on the page, SwiftUI gives every picture and label a shadow of its own.
            .background {
                if appState.isSliding {
                    Rectangle()
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .shadow(color: .black.opacity(0.25), radius: 12)
                        .ignoresSafeArea()
                }
            }
            .offset(x: appState.swipeOffset)
            .background { PageUnderneath() }
            // The page's own width, without the sidebar, is how far it has to slide.
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { appState.pageWidth = $0 }
    }
}

/// What shows while a back swipe slides the current page away: the section's own page
/// when you're one level in, which is the usual Home → video case. Deeper (or in
/// Search, whose results would start blank) it's just the window background.
private struct PageUnderneath: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        if appState.isSliding {
            IsolatedPage(page: AnyView(page))
                .ignoresSafeArea()
        }
    }

    private var page: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor).ignoresSafeArea()
            if appState.path.count == 1 {
                // A stack of its own, so the page's links don't look disabled.
                NavigationStack {
                    switch appState.selectedSection {
                    case .home: HomeView()
                    case .explore: ExploreView()
                    case .subscriptions: SubscriptionsView()
                    case .library: LibraryView()
                    default: EmptyView()
                    }
                }
            }
        }
        .environment(\.isSwipeUnderlay, true)
    }
}

/// Draws a page in a separate hosting view. A page's title and toolbar buttons travel up to
/// the window even from a `.background`, so the page underneath renamed the window and added
/// its buttons to the toolbar mid-swipe. A separate hosting view keeps them to itself.
private struct IsolatedPage: NSViewRepresentable {
    let page: AnyView

    /// Looks, but can't be clicked or scrolled.
    final class Host: NSHostingView<AnyView> {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    /// The app's models and settings don't cross into another hosting view by themselves.
    private func root(_ context: Context) -> AnyView {
        AnyView(page.environment(\.self, context.environment))
    }

    func makeNSView(context: Context) -> Host {
        let host = Host(rootView: root(context))
        host.sceneBridgingOptions = []
        host.sizingOptions = []
        return host
    }

    func updateNSView(_ host: Host, context: Context) {
        host.rootView = root(context)
    }
}
