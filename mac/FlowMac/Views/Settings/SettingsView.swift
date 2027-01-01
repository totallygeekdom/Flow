import SwiftUI
import FlowCore

/// The Settings window (Flow > Settings…, or ⌘,): a sidebar with search beside the open page,
/// like System Settings and like Flow's two-pane settings on an Android tablet.
///
/// The pages are listed in `SettingsIndex.swift`; each one has its own file.
struct SettingsView: View {
    /// The window reopens on the page you used last, as Apple's guidelines ask.
    @AppStorage("settingsPage", store: .standard) private var pageID = SettingsPage.appearance.id
    /// This window's own page stack, holding the sub-page open on top of the sidebar page. It's
    /// the type the main window uses, so the back swipe and its sliding pages work here unchanged.
    @State private var navigation = AppState()
    @State private var query = ""
    @State private var choice: Choice?
    @State private var highlighted: String?

    private enum Choice: Hashable {
        case page(String)
        case result(SettingsSearch.Entry)
    }

    var body: some View {
        @Bindable var navigation = navigation
        NavigationSplitView {
            List(selection: $choice) {
                if query.isEmpty {
                    ForEach(SettingsPage.groups.indices, id: \.self) { index in
                        let group = SettingsPage.groups[index]
                        Section {
                            ForEach(group.pages) { page in
                                Group {
                                    if page.id == SettingsPage.yourTaste.id {
                                        PersonaEntryRow()
                                    } else {
                                        Label(page.title, systemImage: page.symbol)
                                    }
                                }
                                .tag(Choice.page(page.id))
                            }
                        } header: {
                            if let title = group.title { Text(title) }
                        }
                    }
                } else {
                    results
                }
            }
            .searchable(text: $query, placement: .sidebar, prompt: "Search settings")
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            NavigationStack(path: $navigation.path) {
                // A new identity per page, so each one starts from the top.
                detail(SettingsPage.named(pageID)).id(pageID)
                    .navigationDestination(for: String.self) { subpage(SettingsPage.named($0)) }
            }
            // Always there, greyed out on a sidebar page, as in System Settings. A window with no
            // toolbar button gets a short title bar, so this also keeps it one height throughout.
            .toolbar {
                ToolbarItem(placement: .navigation) {
                    IconButton("Back", systemImage: "chevron.backward", shortcut: "⌘[") {
                        navigation.completeBack()
                    }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(navigation.path.isEmpty)
                }
            }
        }
        .environment(navigation)
        .backGesture(navigation)
        .frame(minWidth: SettingsWindowSize.minimumSize.width, idealWidth: 780, maxWidth: .infinity,
               minHeight: SettingsWindowSize.minimumSize.height, idealHeight: 600, maxHeight: .infinity)
        .background(SettingsWindowSize())
        .onAppear { choice = .page(pageID) }
        .onChange(of: SettingsRouter.shared.requestedPage, initial: true) { _, page in
            if let page { show(page) }
        }
        .onChange(of: choice) { _, choice in open(choice) }
        .onChange(of: query) { _, query in
            if query.isEmpty { choice = .page(pageID) }
        }
    }

    @ViewBuilder private var results: some View {
        let found = SettingsSearch.search(query, in: SettingsPage.searchEntries)
        if found.isEmpty {
            Text("No results").foregroundStyle(.secondary)
        }
        ForEach(found, id: \.self) { entry in
            VStack(alignment: .leading) {
                Text(entry.title)
                Text(entry.pageTitle).font(.caption).foregroundStyle(.secondary)
            }
            .tag(Choice.result(entry))
        }
    }

    /// Goes to a page asked for from outside, leaving any search or sub-page.
    private func show(_ page: String) {
        SettingsRouter.shared.requestedPage = nil
        // Directly too: the sidebar choice doesn't change when one of its sub-pages is open.
        open(.page(page))
        choice = .page(pageID)
        query = ""
    }

    private func open(_ choice: Choice?) {
        let id: String
        switch choice {
        case .page(let page):
            id = page
            highlighted = nil
        case .result(let entry):
            id = entry.page
            highlighted = entry.title
        case nil:
            return
        }
        let page = SettingsPage.named(id)
        pageID = page.parent ?? page.id
        navigation.path = NavigationPath()
        guard page.parent != nil else { return }
        navigation.path.append(page.id)
    }

    /// A page opened from a row on another page. Its Back button is the toolbar's, not the
    /// stack's own, so that it has a tooltip and answers ⌘[.
    private func subpage(_ page: SettingsPage) -> some View {
        detail(page)
            .modifier(SwipeBackPage())
            .navigationBarBackButtonHidden()
    }

    /// Sync sends the main profile's library, so the other profiles don't have its page.
    @ViewBuilder private func content(of page: SettingsPage) -> some View {
        if page.id == SettingsPage.linkedDevices.id, !ProfileStorage.running.isDefault {
            ContentUnavailableView("Syncs with your main profile", systemImage: page.symbol,
                                   description: Text("Switch to your main profile to link devices or sync."))
        } else {
            page.content()
        }
    }

    private func detail(_ page: SettingsPage) -> some View {
        ScrollViewReader { proxy in
            content(of: page)
                .formStyle(.grouped)
                .modifier(ReadableSettingsWidth())
                .navigationTitle(page.title)
                .environment(\.highlightedSetting, highlighted)
                .task(id: highlighted) {
                    guard let highlighted else { return }
                    // Give a page that has only just appeared time to lay out its rows.
                    try? await Task.sleep(for: .milliseconds(100))
                    withAnimation { proxy.scrollTo(highlighted, anchor: .center) }
                }
        }
    }
}
