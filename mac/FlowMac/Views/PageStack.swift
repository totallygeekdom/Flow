import SwiftUI

// Keeping the page below alive, so a back swipe can show it. `NavigationStack` takes a page off
// screen as soon as another covers it and can't hand it back, so this stacks several of them:
// layer 0 holds the section's page, layer 1 the first page opened from it, and so on. A link
// opens its page as a new layer on top, and the layer it was clicked in stays as it was.
//
// Off unless `defaults write io.github.aedev.flow.mac keepPagesAlive -bool YES` while it's being
// proven; only the pages that use `pageChrome` behave under it.

extension EnvironmentValues {
    /// Set on a page with another page over it.
    @Entry var isCovered = false
    /// How deep the stack layer holding this page is; nil in the ordinary navigation.
    @Entry var pageLayer: Int? = nil
}

struct PageStack<Root: View, Destinations: ViewModifier>: View {
    let navigation: AppState
    let destinations: Destinations
    let root: () -> Root
    /// Each layer's size when it was last on top. A covered page keeps it, so resizing the
    /// window lays out only the page you're looking at.
    @State private var sizes: [Int: CGSize] = [:]

    init(navigation: AppState, destinations: Destinations, @ViewBuilder root: @escaping () -> Root) {
        self.navigation = navigation
        self.destinations = destinations
        self.root = root
    }

    var body: some View {
        ZStack {
            ForEach(Array(0...navigation.path.count), id: \.self) { layer($0) }
        }
    }

    private func layer(_ depth: Int) -> some View {
        let top = navigation.path.count
        let covered = depth < top
        // The page directly underneath, while a swipe is showing it.
        let revealed = navigation.isSliding && depth == top - 1
        let hidden = covered && !revealed
        let frozen = hidden ? sizes[depth] : nil
        return NavigationStack(path: path(depth)) {
            Group {
                // Above layer 0 the root is never on screen: going back to it removes the layer.
                if depth == 0 { root() } else { Color.clear }
            }
            .modifier(destinations)
        }
        .environment(\.isCovered, covered)
        .environment(\.pageLayer, depth)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { if !covered { sizes[depth] = $0 } }
        .frame(width: frozen?.width, height: frozen?.height)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .opacity(hidden ? 0 : 1)
        // Also turns off the hidden page's keyboard shortcuts.
        .disabled(hidden)
        .allowsHitTesting(!covered)
    }

    /// The part of the path a layer shows. Opening a page from it adds to the whole path, which
    /// the layer doesn't see: the new page appears in a layer of its own.
    private func path(_ depth: Int) -> Binding<NavigationPath> {
        Binding {
            var path = navigation.path
            if path.count > depth { path.removeLast(path.count - depth) }
            return path
        } set: { new in
            // Only the top layer may take pages away (its Back button).
            if new.count > depth || depth == navigation.path.count { navigation.path = new }
        }
    }
}

/// A page's title, toolbar and search, which go away while another page covers it: every page
/// left alive would otherwise still put its own in the window.
///
///     .pageChrome { $0.navigationTitle("History").toolbar { … } }
private struct PageChrome<Chrome: View>: ViewModifier {
    @Environment(\.pageLayer) private var layer
    @Environment(\.isCovered) private var isCovered
    let chrome: (AnyView) -> Chrome

    func body(content: Content) -> some View {
        if layer == nil {
            // The ordinary navigation: applied to the page itself, as before.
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
