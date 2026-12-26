import AppKit
import SwiftUI
import FlowCore

/// The list that hangs from the sidebar's search field, as a Mac search field's suggestions do.
struct SearchSuggestionList: View {
    static let maxHeight: CGFloat = 440

    let suggester: SearchSuggester
    let activate: (SearchSuggester.Row) -> Void
    let fill: (String) -> Void
    let clear: () -> Void
    let dictate: () -> Void
    let heightChanged: (CGFloat) -> Void

    @AppStorage("deepFlowOnSearch") private var deepFlowOnSearch = false
    @AppStorage("deepFlowActive") private var deepFlow = false
    @State private var hovered: String?
    @State private var height: CGFloat = 40

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    // Android's switch above recent searches, when "Show on search" is on.
                    if deepFlowOnSearch {
                        Toggle(isOn: Binding(get: { deepFlow }, set: { DeepFlow.setActive($0) })) {
                            VStack(alignment: .leading) {
                                Text("Deep Flow Mode")
                                Text("Pause learning and search history").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                    }
                    if !suggester.shownRecent.isEmpty {
                        heading("Recent Searches") {
                            Button("Clear", action: clear)
                                .buttonStyle(.borderless)
                                .controlSize(.small)
                                .tooltip("Clear search history")
                        }
                        ForEach(suggester.shownRecent.map(SearchSuggester.Row.recent)) { row($0) }
                        if suggester.shownRecent.count < suggester.recent.count {
                            Button("Show all") { suggester.showsAll = true }
                                .buttonStyle(.borderless)
                                .controlSize(.small)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                        }
                    }
                    if !suggester.remote.isEmpty {
                        heading("Suggestions") { EmptyView() }
                        ForEach(suggester.remote.map(SearchSuggester.Row.suggestion)) { row($0) }
                    }
                    HStack {
                        Text(suggester.rows.isEmpty ? "Type to search, or paste a YouTube link"
                                                    : "Return to search")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        IconButton("Voice search: speak with macOS Dictation, then press Return",
                                   systemImage: "mic", action: dictate)
                            .buttonStyle(.borderless)
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, 4)
                }
                .padding(6)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { new in
                    height = min(new, Self.maxHeight)
                    heightChanged(height)
                }
            }
            .frame(height: height)
            .onChange(of: suggester.selected) { if let id = suggester.selected { proxy.scrollTo(id) } }
        }
    }

    private func heading(_ title: String, @ViewBuilder trailing: () -> some View) -> some View {
        HStack {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Spacer()
            trailing()
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .padding(.bottom, 2)
    }

    private func row(_ row: SearchSuggester.Row) -> some View {
        let isSelected = suggester.selected == row.id
        return HStack(spacing: 4) {
            Button { activate(row) } label: {
                HStack(spacing: 8) {
                    icon(row)
                    switch row {
                    case .recent(let entry):
                        Text(emphasized(entry.query)).lineLimit(1)
                        detail(entry.filter?.summary ?? "", isSelected: isSelected)
                    case .suggestion(let suggestion):
                        Text(emphasized(suggestion.text)).lineLimit(1)
                        detail(suggestion.detail, isSelected: isSelected)
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: 26)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            switch row {
            case .recent(let entry):
                IconButton("Remove from recent searches", systemImage: "xmark") { suggester.remove(entry) }
                    .buttonStyle(.borderless)
            case .suggestion(let suggestion):
                IconButton("Put in the search field", systemImage: "arrow.up.left") { fill(suggestion.text) }
                    .buttonStyle(.borderless)
            }
        }
        .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .padding(.horizontal, 8)
        .background(isSelected ? AnyShapeStyle(Color.accentColor)
                        : AnyShapeStyle(.quaternary.opacity(hovered == row.id ? 1 : 0)),
                    in: .rect(cornerRadius: 7, style: .continuous))
        .onHover { over in
            if over { hovered = row.id } else if hovered == row.id { hovered = nil }
        }
        .id(row.id)
    }

    @ViewBuilder
    private func icon(_ row: SearchSuggester.Row) -> some View {
        switch row {
        case .recent:
            Image(systemName: "clock").frame(width: 18)
        case .suggestion(let suggestion):
            if let url = suggestion.imageURL {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Circle().fill(.quaternary)
                }
                .frame(width: 18, height: 18)
                .clipShape(Circle())
            } else {
                Image(systemName: "magnifyingglass").frame(width: 18)
            }
        }
    }

    @ViewBuilder
    private func detail(_ text: String, isSelected: Bool) -> some View {
        if !text.isEmpty {
            Text(text)
                .font(.caption)
                .foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.secondary))
                .lineLimit(1)
        }
    }

    /// What you typed stays regular and the rest of the suggestion is bold.
    private func emphasized(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        guard !suggester.typed.isEmpty,
              let match = result.range(of: suggester.typed, options: [.caseInsensitive, .anchored]) else {
            return result
        }
        result.font = .body.weight(.semibold)
        result[match].font = .body
        return result
    }
}

/// The window the list lives in. It never takes the keyboard, so typing carries on in the field.
@MainActor
final class SearchSuggestionWindow {
    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { false }
    }

    private final class Hosting: NSHostingView<SearchSuggestionList> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private var panel: Panel?
    private weak var field: NSView?
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var height: CGFloat = 40
    /// Called when a click elsewhere, a resize or leaving the app closes the list.
    var dismissed: () -> Void = {}

    var isShown: Bool { panel?.isVisible == true }

    func show(under field: NSView, content: () -> SearchSuggestionList) {
        guard let window = field.window else { return }
        self.field = field
        if self.panel == nil { self.panel = makePanel(content()) }
        guard let panel = self.panel else { return }
        panel.appearance = window.effectiveAppearance
        place()
        guard !panel.isVisible else { return }
        window.addChildWindow(panel, ordered: .above)

        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.clicked(event) }
            return event
        }
        let center = NotificationCenter.default
        for (name, object) in [(NSWindow.didResizeNotification, window as AnyObject?),
                               (NSApplication.didResignActiveNotification, nil)] {
            observers.append(center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.dismiss() }
            })
        }
    }

    func resize(to new: CGFloat) {
        height = new
        place()
    }

    func hide() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    private func dismiss() {
        hide()
        dismissed()
    }

    private func clicked(_ event: NSEvent) {
        guard let field, event.window !== panel else { return }
        if event.window === field.window, field.bounds.contains(field.convert(event.locationInWindow, from: nil)) {
            return
        }
        dismiss()
    }

    private func place() {
        guard let panel, let field, let window = field.window else { return }
        let anchor = window.convertToScreen(field.convert(field.bounds, to: nil))
        let width = max(anchor.width, 340)
        panel.setFrame(NSRect(x: anchor.minX, y: anchor.minY - 6 - height, width: width, height: height), display: true)
        panel.invalidateShadow()
    }

    private func makePanel(_ content: SearchSuggestionList) -> Panel {
        let panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false

        // The material a menu has, blurring the page behind the window.
        let background = NSVisualEffectView()
        background.material = .menu
        background.state = .active
        background.blendingMode = .behindWindow
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.cornerCurve = .continuous
        background.layer?.masksToBounds = true

        let hosting = Hosting(rootView: content)
        hosting.sizingOptions = []
        hosting.translatesAutoresizingMaskIntoConstraints = false
        background.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: background.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
        panel.contentView = background
        return panel
    }
}
