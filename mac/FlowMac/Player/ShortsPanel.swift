import SwiftUI
import FlowCore

/// The panel beside the Shorts player: a Short's comments, or its description.
struct ShortsPanel: View {
    enum Kind: String {
        case comments = "Comments"
        case description = "Description"
    }

    let kind: Kind
    let short: Video
    let info: ShortInfo?
    let close: () -> Void

    @Environment(PlayerController.self) private var controller
    @State private var store = CommentsStore()
    @Environment(LibraryModel.self) private var library

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Design.panelRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch kind {
                    case .comments: comments
                    case .description: description
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .clipShape(shape)
        .glassEffect(.regular, in: shape)
        // The Shorts page is dark in either appearance, so its panel is too.
        .environment(\.colorScheme, .dark)
        .task(id: commentsSource?.token) {
            guard kind == .comments, let source = commentsSource else { return }
            store.isShort = source.isShort
            await store.start(source.token)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(kind.rawValue).font(.headline)
            if kind == .comments, let count = store.countText, !count.isEmpty {
                Text(count).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            if kind == .comments, store.sorts.count > 1
                || store.showsSaved || library.data.savedComments.contains(where: { $0.targetId == short.id }) {
                sortMenu
            }
            if kind == .comments, !store.comments.isEmpty {
                IconButton(store.isSearchOpen ? "Close search" : "Search comments", systemImage: "magnifyingglass") {
                    if store.isSearchOpen { store.closeSearch() } else { store.isSearchOpen = true }
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .clickable()
            }
            // Escape closes the panel too.
            IconButton("Close", systemImage: "xmark", shortcut: "Esc", action: close)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .keyboardShortcut(.cancelAction)
                .clickable()
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    private var sortMenu: some View {
        Menu {
            // One past the orders is Saved.
            Picker("Sort comments", selection: Binding(
                get: { store.showsSaved ? store.sortTitles.count : store.sortIndex },
                set: { index in
                    if index == store.sortTitles.count {
                        store.showsSaved = true
                    } else {
                        Task { await store.choose(index) }
                    }
                }
            )) {
                ForEach(Array(store.sortTitles.enumerated()), id: \.offset) { index, title in
                    Text(title).tag(index)
                }
                Text("Saved").tag(store.sortTitles.count)
            }
            .pickerStyle(.inline)
        } label: {
            Label("Sort comments", systemImage: "line.3.horizontal.decrease")
                .labelStyle(.iconOnly)
        }
        .menuIndicator(.hidden)
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .fixedSize()
        .hoverHelp("Sort comments")
        .clickable()
    }

    /// Where the comments come from. A Short's own panel sometimes comes without them: then the
    /// watch page's are used, as Android does.
    private var commentsSource: (token: String, isShort: Bool)? {
        if let token = info?.commentsToken { return (token, true) }
        if controller.info?.video.id == short.id, let token = controller.commentsToken { return (token, false) }
        return nil
    }

    @ViewBuilder
    private var comments: some View {
        if info?.commentsTurnedOff == true {
            Text("Comments are turned off.").foregroundStyle(.secondary)
        } else if commentsSource == nil || store.isLoading {
            ProgressView().frame(maxWidth: .infinity)
        } else {
            CommentsList(store: store)
                .environment(\.commentTarget, SavedCommentTarget(short, isShort: true))
            if store.hasLoaded, store.comments.isEmpty, store.nextToken == nil, !store.failed {
                Text("No comments yet.").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var description: some View {
        Text(short.title).font(.title3.bold()).selectableText()
        HStack {
            if let views = short.viewCount { Text("\(views.formatted()) views") }
            if let published = short.publishedText { Text(published) }
        }
        .foregroundStyle(.secondary)
        if let text = info?.description, !text.isEmpty {
            LinkedText(text: text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
