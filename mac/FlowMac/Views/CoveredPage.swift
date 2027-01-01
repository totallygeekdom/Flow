import SwiftUI

// The window has one title bar, and every page a section has open is alive under the top one
// (`PageStack`), as are they all under a video. So a page hands its title up, and puts its buttons
// in the title bar only while it's the one on screen. Each does that through these, so the title
// bar only ever has one thing writing to it: fighting SwiftUI for it made it flicker.

extension EnvironmentValues {
    /// True on a page that's covered or left: no title bar items, tooltips, pointing hand or
    /// text selection.
    @Entry var isPageHidden = false
}

struct PageTitleKey: PreferenceKey {
    static var defaultValue: String? { nil }
    static func reduce(value: inout String?, nextValue: () -> String?) { value = value ?? nextValue() }
}

struct PageSubtitleKey: PreferenceKey {
    static var defaultValue: String? { nil }
    static func reduce(value: inout String?, nextValue: () -> String?) { value = value ?? nextValue() }
}

extension View {
    /// A page's title. `PageStack` shows the top page's, so use this and not `.navigationTitle`.
    func pageTitle(_ title: String) -> some View { preference(key: PageTitleKey.self, value: title) }

    func pageSubtitle(_ subtitle: String) -> some View {
        preference(key: PageSubtitleKey.self, value: subtitle)
    }

    /// A page's `.toolbar`, empty while it's covered.
    func pageToolbar<Items: View>(@ViewBuilder _ items: @escaping () -> Items) -> some View {
        modifier(PageViews(items: items))
    }

    /// The same for toolbar items with placements of their own.
    func pageToolbar<Items: ToolbarContent>(@ToolbarContentBuilder _ items: @escaping () -> Items) -> some View {
        modifier(PageItems(items: items))
    }
}

private struct PageViews<Items: View>: ViewModifier {
    @Environment(\.isPageHidden) private var isPageHidden
    let items: () -> Items

    func body(content: Content) -> some View {
        content.toolbar {
            if !isPageHidden { items() }
        }
    }
}

private struct PageItems<Items: ToolbarContent>: ViewModifier {
    @Environment(\.isPageHidden) private var isPageHidden
    let items: () -> Items

    func body(content: Content) -> some View {
        content.toolbar {
            if !isPageHidden { items() }
        }
    }
}
