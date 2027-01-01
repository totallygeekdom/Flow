import AppKit
import SwiftUI

// The window has one title bar, and a video laid over the pages belongs to none of their
// navigation stacks. So while it's up, the page underneath shows the video's title there and puts
// its own buttons away. Each page does this itself, through these, so the title bar only ever has
// one thing writing to it: fighting SwiftUI for it from AppKit made it flicker.

extension EnvironmentValues {
    /// The title of the video lying over the pages, or nil when there's none.
    @Entry var coveringTitle: String? = nil
    /// True on a page that's covered or left: no tooltips, pointing hand or text selection.
    @Entry var isPageHidden = false
}

extension View {
    /// Tells the pages inside which video lies over them. The stack's first page and each pushed
    /// page need this of their own: on the Mac a pushed page is hosted apart, and a value set
    /// around the stack doesn't reach it.
    func covered(by title: @escaping () -> String?) -> some View { modifier(Covered(title: title)) }

    /// A page's `.navigationTitle`, which gives way to the video's.
    func pageTitle(_ title: String) -> some View { modifier(PageTitle(title: title)) }

    /// A page's `.toolbar`, empty while a video is over it.
    func pageToolbar<Items: View>(@ViewBuilder _ items: @escaping () -> Items) -> some View {
        modifier(PageViews(items: items))
    }

    /// The same for toolbar items with placements of their own.
    func pageToolbar<Items: ToolbarContent>(@ToolbarContentBuilder _ items: @escaping () -> Items) -> some View {
        modifier(PageItems(items: items))
    }
}

private struct Covered: ViewModifier {
    let title: () -> String?

    // Read in here, so a change redraws the page it's on.
    func body(content: Content) -> some View {
        let covering = title()
        content
            .environment(\.coveringTitle, covering)
            // Out of reach too: the video lies over it, but hover can get through.
            .environment(\.isPageHidden, covering != nil)
            .allowsHitTesting(covering == nil)
    }
}

private struct PageTitle: ViewModifier {
    @Environment(\.coveringTitle) private var covering
    let title: String

    func body(content: Content) -> some View {
        content.navigationTitle(covering ?? title)
    }
}

private struct PageViews<Items: View>: ViewModifier {
    @Environment(\.coveringTitle) private var covering
    let items: () -> Items

    func body(content: Content) -> some View {
        content.toolbar {
            if covering == nil { items() }
        }
    }
}

private struct PageItems<Items: ToolbarContent>: ViewModifier {
    @Environment(\.coveringTitle) private var covering
    let items: () -> Items

    func body(content: Content) -> some View {
        content.toolbar {
            if covering == nil { items() }
        }
    }
}

/// Puts away the search field a page keeps in the title bar. `.searchable` can't be turned off
/// without rebuilding the page, so this one thing is hidden from outside.
struct SearchFieldCover: NSViewRepresentable {
    let covered: Bool

    final class Watcher: NSView {
        var covered = false {
            didSet {
                apply()
                if covered != oldValue { applySoon() }
            }
        }
        private var observers: [NSObjectProtocol] = []
        private(set) var putAway: [NSToolbarItem] = []
        private var watches: [NSKeyValueObservation] = []

        // It's only here to know the window.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers = []
            guard let window else { return }
            observers = [
                NotificationCenter.default.addObserver(
                    forName: NSWindow.didUpdateNotification, object: window, queue: .main
                ) { [weak self] _ in MainActor.assumeIsolated { self?.apply() } },
                // On a pushed page SwiftUI puts the field in afresh, with no window update to say so.
                NotificationCenter.default.addObserver(
                    forName: NSToolbar.willAddItemNotification, object: nil, queue: .main
                ) { [weak self] _ in MainActor.assumeIsolated { self?.applySoon() } },
            ]
            apply()
        }

        /// Now and a few times after: SwiftUI settles the title bar over several turns.
        private func applySoon() {
            for delay in [0, 50, 200, 500] {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) { [weak self] in
                    MainActor.assumeIsolated { self?.apply() }
                }
            }
        }

        /// One compact width for every page's field, focused or not, about what Apple's own apps
        /// use. Left alone it takes what room there is and changes as you click into it.
        private static let fieldWidth: CGFloat = 200
        private static let widthName = "flow.searchFieldWidth"

        private func holdWidth(of item: NSSearchToolbarItem) {
            if item.preferredWidthForSearchField != Self.fieldWidth {
                item.preferredWidthForSearchField = Self.fieldWidth
            }
            let field = item.searchField
            guard !field.constraints.contains(where: { $0.identifier == Self.widthName }) else { return }
            let width = field.widthAnchor.constraint(equalToConstant: Self.fieldWidth)
            width.identifier = Self.widthName
            // Short of required, so a narrow window can still fold the field into its button.
            width.priority = NSLayoutConstraint.Priority(999)
            width.isActive = true
        }

        private func apply() {
            for case let item as NSSearchToolbarItem in window?.toolbar?.items ?? [] { holdWidth(of: item) }
            guard covered else {
                watches = []
                putAway.forEach { $0.isHidden = false }
                putAway = []
                return
            }
            for item in window?.toolbar?.items ?? [] where item is NSSearchToolbarItem {
                if !putAway.contains(where: { $0 === item }) {
                    putAway.append(item)
                    // And if SwiftUI shows the same one again.
                    watches.append(item.observe(\.isHidden) { [weak self] _, _ in
                        DispatchQueue.main.async { MainActor.assumeIsolated { self?.apply() } }
                    })
                }
                if !item.isHidden { item.isHidden = true }
            }
        }
    }

    func makeNSView(context: Context) -> Watcher { Watcher() }

    func updateNSView(_ view: Watcher, context: Context) { view.covered = covered }
}
