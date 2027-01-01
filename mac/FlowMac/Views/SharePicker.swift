import AppKit
import SwiftUI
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

    /// An unseen view behind the button the picker points at.
    weak var anchor: NSView?
    private var picker: NSSharingServicePicker?
    private var rows: [Row] = []
    private var own: [NSSharingService] = []
    private var shared = ""
    private let log = Logger(subsystem: "io.github.aedev.flow.mac", category: "share")
    /// The system's own Copy was used on the link.
    private var copiedBySystem: () -> Void = {}

    /// `text` is a bare link or a message with one in it (see `VideoShare`).
    func show(text: String, rows: [Row], copiedBySystem: @escaping () -> Void) {
        log.notice("share asked, button \(self.anchor != nil), in a window \(self.anchor?.window != nil)")
        // Never nothing at all: without the button's place, the menu opens at the pointer, which
        // is on the button just clicked.
        var place = anchor.flatMap { $0.window == nil ? nil : (view: $0, rect: $0.bounds) }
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
        let picker = NSSharingServicePicker(items: [item])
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

/// Put behind the button the share menu should open at.
struct ShareAnchor: NSViewRepresentable {
    let picker: SharePicker

    /// Only a place to point at. A plain AppKit view behind a SwiftUI button can take its clicks.
    private final class Place: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> NSView {
        let view = Place()
        picker.anchor = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { picker.anchor = view }
}
