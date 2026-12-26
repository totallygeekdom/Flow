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
    private var link = ""
    /// The system's own Copy was used on the link.
    private var copiedBySystem: () -> Void = {}

    func show(link: String, rows: [Row], copiedBySystem: @escaping () -> Void) {
        guard let anchor, anchor.window != nil, let url = URL(string: link) else { return }
        self.link = link
        self.rows = rows
        self.copiedBySystem = copiedBySystem
        let picker = NSSharingServicePicker(items: [url])
        picker.delegate = self
        self.picker = picker
        picker.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
    }

    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, sharingServicesForItems items: [Any],
                              proposedSharingServices proposed: [NSSharingService]) -> [NSSharingService] {
        own = rows.map { row in
            NSSharingService(title: row.title,
                             image: NSImage(systemSymbolName: row.symbol, accessibilityDescription: nil) ?? NSImage(),
                             alternateImage: nil, handler: row.action)
        }
        let titles = proposed.map(\.title).joined(separator: ", ")
        Logger(subsystem: "io.github.aedev.flow.mac", category: "share")
            .notice("system offers: \(titles, privacy: .public)")
        return own + proposed
    }

    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        guard let service, !own.contains(service) else { return }
        // The system's Copy says nothing. Its title is in the Mac's language, so it is known by
        // what it leaves on the clipboard.
        let before = NSPasteboard.general.changeCount
        let link = link
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            let board = NSPasteboard.general
            let text = board.string(forType: .string) ?? board.string(forType: .URL)
            if board.changeCount != before, text == link { copiedBySystem() }
        }
    }
}

/// Put behind the button the share menu should open at.
struct ShareAnchor: NSViewRepresentable {
    let picker: SharePicker

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        picker.anchor = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { picker.anchor = view }
}
