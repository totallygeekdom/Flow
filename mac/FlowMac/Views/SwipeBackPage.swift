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

/// What shows while a back swipe slides the current page away: a picture of the page you
/// came from, taken as you left it, so it's where you had scrolled to and nothing reloads.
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

/// Sits behind the navigation stack, the same size as its pages, and photographs that part of
/// the window when `AppState` asks. It draws the app's own views, so it needs no permission.
struct PageCamera: NSViewRepresentable {
    @Environment(AppState.self) private var appState

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        appState.capturePage = { [weak view] in
            guard let view, let content = view.window?.contentView else { return nil }
            let rect = view.convert(view.bounds, to: content)
            guard !rect.isEmpty, let bitmap = content.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
            content.cacheDisplay(in: rect, to: bitmap)
            let image = NSImage(size: rect.size)
            image.addRepresentation(bitmap)
            return image
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
