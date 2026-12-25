import SwiftUI

// Keeping the first page alive, so a back swipe can show it. `NavigationStack` takes a page off
// screen as soon as another covers it and can't hand it back, so this puts two of them on top of
// each other: layer 0 holds the section's page, layer 1 everything opened from it, which behaves
// as it always has. Only the section's page is ever covered, so only it needs `pageChrome`.
//
// Off unless `defaults write io.github.aedev.flow.mac keepPagesAlive -bool YES` while it's being
// proven.

extension EnvironmentValues {
    /// Set on a page with another page over it.
    @Entry var isCovered = false
    /// The stack layer holding this page; nil in the ordinary navigation.
    @Entry var pageLayer: Int? = nil
}

struct PageStack<Root: View, Destinations: ViewModifier>: View {
    let navigation: AppState
    let destinations: Destinations
    let root: () -> Root
    /// The first page's size when it was last on top. Covered, it keeps it, so resizing the
    /// window lays out only the page you're looking at.
    @State private var size: CGSize?

    init(navigation: AppState, destinations: Destinations, @ViewBuilder root: @escaping () -> Root) {
        self.navigation = navigation
        self.destinations = destinations
        self.root = root
    }

    var body: some View {
        ZStack {
            first
            opened
        }
    }

    private var first: some View {
        let covered = !navigation.path.isEmpty
        // Shown while a swipe is uncovering it.
        let hidden = covered && !(navigation.isSliding && navigation.path.count == 1)
        let frozen = hidden ? size : nil
        return NavigationStack(path: nothing) {
            root().modifier(destinations)
        }
        .environment(\.isCovered, covered)
        .environment(\.pageLayer, 0)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { if !covered { size = $0 } }
        .frame(width: frozen?.width, height: frozen?.height)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .opacity(hidden ? 0 : 1)
        // Also turns off the hidden page's keyboard shortcuts.
        .disabled(hidden)
        .allowsHitTesting(!covered)
    }

    /// Always there, even with nothing open: a stack created with a page already in its path
    /// showed only its blank root. With nothing open it sits unseen under the first page.
    private var opened: some View {
        @Bindable var navigation = navigation
        let empty = navigation.path.isEmpty
        return NavigationStack(path: $navigation.path) {
            Color.clear.modifier(destinations)
        }
        .environment(\.pageLayer, 1)
        .opacity(empty ? 0 : 1)
        .allowsHitTesting(!empty)
        .zIndex(empty ? -1 : 1)
    }

    /// The first layer never navigates: what's opened from it goes to the layer above.
    private var nothing: Binding<NavigationPath> {
        Binding { NavigationPath() } set: { if !$0.isEmpty { navigation.path = $0 } }
    }
}

/// A first page's title, toolbar and search, which go away while another page covers it: kept
/// alive, it would otherwise still put its own in the window.
///
///     .pageChrome { $0.navigationTitle("Library") }
private struct PageChrome<Chrome: View>: ViewModifier {
    @Environment(\.pageLayer) private var layer
    @Environment(\.isCovered) private var isCovered
    let chrome: (AnyView) -> Chrome

    func body(content: Content) -> some View {
        if layer != 0 {
            // Never covered by us: applied to the page itself, as before.
            chrome(AnyView(content))
        } else {
            content.background {
                if !isCovered { chrome(AnyView(Color.clear)) }
            }
        }
    }
}

extension View {
    func pageChrome<Chrome: View>(@ViewBuilder _ chrome: @escaping (AnyView) -> Chrome) -> some View {
        modifier(PageChrome(chrome: chrome))
    }
}
