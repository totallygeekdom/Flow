import SwiftUI
import FlowCore

/// Android's tab switches, tab order and default tab (Settings > Appearance > Navigation), for the
/// Mac's sidebar. Search has no row here: it is always the field above the sidebar.
struct SidebarSheet: View {
    @AppStorage("sidebarOrder") private var order = ""
    @AppStorage("sidebarDefaultTab") private var defaultTab = 0
    @AppStorage("shortsContentEnabled") private var shortsContent = true
    @AppStorage("sidebarShows.home") private var home = true
    @AppStorage("sidebarShows.shorts") private var shorts = true
    @AppStorage("sidebarShows.explore") private var explore = false
    @AppStorage("sidebarShows.downloads") private var downloads = false
    @AppStorage("sidebarShows.localMedia") private var localMedia = false
    @Environment(\.dismiss) private var dismiss

    private var visible: [SidebarItem] {
        SidebarItem.visible(order: order) { item in
            shownBinding(item)?.wrappedValue ?? true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            List {
                Section("Drag to reorder") {
                    ForEach(SidebarItem.ordered(order)) { item in
                        row(item)
                    }
                    .onMove { from, to in
                        var items = SidebarItem.ordered(order)
                        items.move(fromOffsets: from, toOffset: to)
                        order = items.compactMap(\.androidID).map(String.init).joined(separator: ",")
                    }
                }
                Section {
                    Picker("Open Flow on", selection: Binding(
                        get: { SidebarItem.start(preferred: defaultTab, visible: visible).androidID ?? 0 },
                        set: { defaultTab = $0 }
                    )) {
                        ForEach(visible) { Text($0.title).tag($0.androidID ?? 0) }
                    }
                }
            }
            HStack {
                Button("Reset") {
                    order = ""
                    defaultTab = 0
                    (home, shorts, explore, downloads, localMedia) = (true, true, false, false, false)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 400, height: 460)
    }

    private func row(_ item: SidebarItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.systemImage)
                .foregroundStyle(.secondary)
                .frame(width: 22)
            VStack(alignment: .leading) {
                Text(item.title)
                if item == .shorts, !shortsContent {
                    Text("Shorts are off in Content settings").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
            Toggle(item.title, isOn: shownBinding(item) ?? .constant(true))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(!item.canHide || (item == .shorts && !shortsContent))
        }
        .padding(.vertical, 2)
    }

    /// Nil for the rows that always show.
    private func shownBinding(_ item: SidebarItem) -> Binding<Bool>? {
        switch item {
        case .home: $home
        case .shorts: shortsContent ? $shorts : .constant(false)
        case .explore: $explore
        case .downloads: $downloads
        case .localMedia: $localMedia
        case .subscriptions, .search, .library: nil
        }
    }
}
