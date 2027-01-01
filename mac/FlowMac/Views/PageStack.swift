import SwiftUI

/// A section's pages, laid over each other and all kept as you left them, so a back swipe shows
/// the real page behind. `NavigationStack` on the Mac takes a covered page out of the window, which
/// leaves nothing to show.
///
/// Only the top page has the title bar, tooltips, clicks and keyboard shortcuts (`isPageHidden`).
/// Pages stay appeared while covered, so one that plays or polls must watch that value.
struct PageStack<Root: View, Page: View>: View {
    let path: PagePath
    /// How far the top page has been swiped, or nil when no swipe is moving it.
    var swipe: CGFloat? = nil
    /// The title of a video lying over the pages.
    var coveringTitle: String? = nil
    /// Adds a Back button that calls this, while a page is open.
    var back: (() -> Void)? = nil
    @ViewBuilder let root: () -> Root
    @ViewBuilder let page: (AnyHashable) -> Page

    /// How many pages, counting down from the top, are kept besides the first. A longer chain
    /// (channel to channel to channel) drops the oldest, which load again when you get back to them.
    static var kept: Int { 5 }

    /// By page; nil is the first page.
    @State private var titles: [UUID?: String] = [:]
    @State private var subtitles: [UUID?: String] = [:]

    var body: some View {
        let top = path.entries.last?.id
        ZStack {
            slot(nil, depth: 0) { root() }
            ForEach(Array(path.entries.enumerated()), id: \.element.id) { index, entry in
                slot(entry.id, depth: index + 1) { page(entry.value) }
            }
        }
        .navigationTitle(coveringTitle ?? titles[top] ?? "")
        .navigationSubtitle(coveringTitle == nil ? subtitles[top] ?? "" : "")
        .toolbar {
            if let back, !path.isEmpty, coveringTitle == nil {
                ToolbarItem(placement: .navigation) {
                    ToolbarIconButton("Back", systemImage: "chevron.backward", action: back)
                }
            }
        }
    }

    private func slot<Content: View>(_ key: UUID?, depth: Int,
                                     @ViewBuilder _ content: () -> Content) -> some View {
        let isTop = depth == path.count
        let isShown = isTop || (swipe != nil && depth == path.count - 1)
        let isCovered = !isTop || coveringTitle != nil
        let isKept = depth == 0 || path.count - depth < Self.kept
        return ZStack {
            if isKept {
                content()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onPreferenceChange(PageTitleKey.self) { titles[key] = $0 ?? "" }
                    .onPreferenceChange(PageSubtitleKey.self) { subtitles[key] = $0 ?? "" }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.isPageHidden, isCovered)
        .allowsHitTesting(!isCovered)
        // Its keyboard shortcuts must not answer from underneath.
        .disabled(!isShown)
        // A solid backdrop, only while sliding. The shadow goes on this rectangle alone: put on
        // the page, SwiftUI gives every picture and label a shadow of its own.
        .background {
            if isTop, depth > 0, swipe != nil {
                Rectangle()
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .shadow(color: .black.opacity(0.25), radius: 12)
                    .ignoresSafeArea()
            }
        }
        .offset(x: isTop && depth > 0 ? swipe ?? 0 : 0)
        .opacity(isShown ? 1 : 0)
        .accessibilityHidden(!isTop)
        .zIndex(Double(depth))
    }
}
