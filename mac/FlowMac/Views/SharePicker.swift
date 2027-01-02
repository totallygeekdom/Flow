import AppKit
import SwiftUI
import UniformTypeIdentifiers
import os

/// macOS's share menu, with rows of the app's own in it. AppKit's picker and not a ShareLink,
/// which takes no additions.
@MainActor
final class SharePicker: NSObject, NSSharingServicePickerDelegate {
    struct Row {
        let title: String
        let symbol: String
        let action: () -> Void
    }

    nonisolated override init() { super.init() }

    /// Where the menu can open from.
    enum Spot { case button, more }

    private final class Anchor {
        weak var view: NSView?
        init(_ view: NSView) { self.view = view }
    }

    /// Unseen views behind the Share button and behind More. Each is kept by itself, as SwiftUI
    /// makes and drops them in no set order while the row refits.
    private var anchors: [Spot: Anchor] = [:]

    func place(_ view: NSView, at spot: Spot) { anchors[spot] = Anchor(view) }

    /// The one of `spot`'s views that's on screen now, if any.
    private func shown(_ spot: Spot) -> NSView? {
        anchors[spot]?.view.flatMap { $0.window == nil || $0.bounds.isEmpty ? nil : $0 }
    }
    private var picker: NSSharingServicePicker?
    private var rows: [Row] = []
    private var own: [NSSharingService] = []
    private var shared = ""
    private let log = Logger(subsystem: "io.github.aedev.flow.mac", category: "share")
    /// The system's own Copy was used on the link.
    private var copiedBySystem: () -> Void = {}

    /// `text` is a bare link or a message with one in it (see `VideoShare`).
    /// `title` heads the menu; left to itself, macOS heads it with what it reads off the page.
    func show(text: String, title: String, thumbnail: URL?, rows: [Row],
              copiedBySystem: @escaping () -> Void) {
        let button = shown(.button)
        let anchor = button ?? shown(.more)
        let at = anchor.map { NSStringFromRect($0.convert($0.bounds, to: nil)) } ?? "nowhere"
        log.notice("share asked, button \(button != nil), more \(self.shown(.more) != nil), at \(at, privacy: .public)")
        // Never nothing at all: without a button's place, the menu opens at the pointer.
        var place = anchor.map { (view: $0, rect: $0.bounds) }
        if place == nil, let window = NSApp.keyWindow, let content = window.contentView {
            let pointer = content.convert(window.mouseLocationOutsideOfEventStream, from: nil)
            place = (content, NSRect(x: pointer.x, y: pointer.y, width: 1, height: 1))
        }
        guard let place else { return log.error("share has no window to open in") }
        self.shared = text
        self.rows = rows
        self.copiedBySystem = copiedBySystem
        // A bare link goes as a link, which AirDrop and Safari's services want.
        let item: Any = URL(string: text).flatMap { $0.scheme == "https" ? $0 : nil } ?? text
        let picker = NSSharingServicePicker(items: [Preview(item: item, title: title, thumbnail: thumbnail)])
        picker.delegate = self
        self.picker = picker
        picker.show(relativeTo: place.rect, of: place.view, preferredEdge: .minY)
    }

    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, sharingServicesForItems items: [Any],
                              proposedSharingServices proposed: [NSSharingService]) -> [NSSharingService] {
        own = rows.map { row in
            NSSharingService(title: row.title,
                             image: NSImage(systemSymbolName: row.symbol, accessibilityDescription: nil) ?? NSImage(),
                             alternateImage: nil, handler: row.action)
        }
        let titles = proposed.map(\.title).joined(separator: ", ")
        log.notice("system offers: \(titles, privacy: .public)")
        return own + proposed
    }

    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        guard let service, !own.contains(service) else { return }
        // The system's Copy says nothing. Its title is in the Mac's language, so it is known by
        // what it leaves on the clipboard.
        let before = NSPasteboard.general.changeCount
        let shared = shared
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            let board = NSPasteboard.general
            let text = board.string(forType: .string) ?? board.string(forType: .URL)
            if board.changeCount != before, text == shared { copiedBySystem() }
        }
    }
}

/// What's shared, with the name and picture to head the menu.
private final class Preview: NSObject, NSPreviewRepresentableActivityItem {
    let item: Any
    let title: String?
    let imageProvider: NSItemProvider?
    let iconProvider: NSItemProvider? = nil

    init(item: Any, title: String, thumbnail: URL?) {
        self.item = item
        self.title = title
        imageProvider = thumbnail.map { url in
            let provider = NSItemProvider()
            provider.registerDataRepresentation(forTypeIdentifier: UTType.jpeg.identifier,
                                                visibility: .all) { done in
                URLSession.shared.dataTask(with: url) { data, _, error in done(data, error) }.resume()
                return nil
            }
            return provider
        }
    }
}

/// Put behind a button the share menu can open at.
struct ShareAnchor: NSViewRepresentable {
    let picker: SharePicker
    let spot: SharePicker.Spot

    /// Only a place to point at. A plain AppKit view behind a SwiftUI button can take its clicks.
    private final class Place: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> NSView {
        let view = Place()
        picker.place(view, at: spot)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { picker.place(view, at: spot) }
}
