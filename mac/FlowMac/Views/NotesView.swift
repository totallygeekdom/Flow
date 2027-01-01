import AppKit
import SwiftUI
import FlowCore

struct NotesPage: Hashable {}

/// Android's Notes page as on a tablet: the list beside the open note, or one at a time in a
/// narrow window. A note's times play the video from there.
struct NotesView: View {
    private enum Filter: String, CaseIterable {
        case all = "All", videos = "Videos", channels = "Channels"
    }

    private enum Sort: String, CaseIterable {
        case recent = "Recently edited", oldest = "Oldest first", title = "Title", custom = "Custom order"
    }

    @Environment(LibraryModel.self) private var library
    @Environment(AppState.self) private var appState
    @Environment(PlayerController.self) private var playerController
    @AppStorage("notesSort") private var sort = Sort.recent
    @State private var query = ""
    @State private var filter = Filter.all
    @State private var openKey: String?
    @State private var selecting = false
    @State private var selection: Set<String> = []
    @State private var reordering = false
    @State private var editing: Note?
    @State private var draft = ""
    @State private var deleted: [Note] = []
    @State private var width: CGFloat = 0

    private var twoPane: Bool { width >= 840 }

    /// The chosen kind, matching every word searched for, in the chosen order.
    private var visible: [Note] {
        let words = query.split(separator: " ")
        let found = library.data.notes.filter { note in
            if filter == .videos && note.kind != .video || filter == .channels && note.kind != .channel { return false }
            let text = [note.text, note.info.title, note.info.channelName].compactMap { $0 }.joined(separator: " ")
            return words.allSatisfy { text.localizedStandardContains($0) }
        }
        switch sort {
        case .recent: return found
        case .oldest: return found.sorted { $0.info.updatedAt < $1.info.updatedAt }
        case .title:
            return found.sorted {
                ($0.info.title ?? $0.text).localizedStandardCompare($1.info.title ?? $1.text) == .orderedAscending
            }
        case .custom:
            // `found` is newest first and the sort is stable, so notes never placed keep that order.
            return found.sorted { ($0.info.position ?? .max) < ($1.info.position ?? .max) }
        }
    }

    var body: some View {
        let shown = visible
        let open = library.data.notes.first { $0.id == openKey } ?? (twoPane ? shown.first : nil)
        Group {
            if reordering {
                reorderList(shown)
            } else {
                // The list stays where it is at every width, only shrunk away behind an open note
                // in a narrow window. Removing a List while the window is resized crashed the app.
                let listShows = twoPane || open == nil
                HStack(spacing: 0) {
                    list(shown, open: twoPane ? open?.id : nil)
                        .frame(width: twoPane ? 360 : listShows ? nil : 0)
                        .opacity(listShows ? 1 : 0)
                        .disabled(!listShows)
                        .accessibilityHidden(!listShows)
                    if let open {
                        detail(open)
                            .backWithin(active: !twoPane, close: { openKey = nil }) { list(shown, open: nil) }
                    } else if twoPane {
                        ContentUnavailableView("Pick a note to read it here", systemImage: "note.text")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .oneTitleBarBlur()
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .safeAreaInset(edge: .bottom) { bottomBar(shown) }
        .pageTitle(reordering ? "Reorder notes" : "Notes")
        .pageSearch(text: $query, prompt: "Search notes")
        .pageToolbar { toolbar(shown) }
        .sheet(item: $editing) { note in editor(note) }
    }

    @ToolbarContentBuilder
    private func toolbar(_ shown: [Note]) -> some ToolbarContent {
        ToolbarItemGroup {
            if reordering {
                Button("Done") { reordering = false }
            } else if selecting {
                Button("Select All") {
                    let all = Set(shown.map(\.id))
                    selection = selection == all ? [] : all
                }
                Button("Cancel") { endSelecting() }
            } else if !library.data.notes.isEmpty {
                Menu {
                    Picker("Sort notes", selection: $sort) {
                        ForEach(Sort.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label("Sort notes", systemImage: "arrow.up.arrow.down")
                }
                .hoverHelp("Sort notes")
                ToolbarIconButton("Select notes", systemImage: "checklist") { selecting = true }
            }
        }
    }

    private func list(_ notes: [Note], open: String?) -> some View {
        List {
            Picker("Kind", selection: $filter) {
                ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .labelsHidden()
            if notes.isEmpty {
                if library.data.notes.isEmpty {
                    ContentUnavailableView(
                        "No notes yet", systemImage: "note.text",
                        description: Text("Add one from a video's Note button or a channel's subscribe menu. Times like 12:34 become links."))
                } else {
                    ContentUnavailableView("No notes match", systemImage: "magnifyingglass",
                                           description: Text("Try other words or another filter"))
                }
            }
            ForEach(notes) { note in
                HStack(spacing: 8) {
                    if selecting {
                        Image(systemName: selection.contains(note.id) ? "checkmark.circle.fill" : "circle")
                    }
                    row(note)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if selecting {
                        if selection.remove(note.id) == nil { selection.insert(note.id) }
                    } else {
                        openKey = note.id
                    }
                }
                .accessibilityAddTraits(.isButton)
                .clickable()
                .listRowBackground(note.id == open ? Color.accentColor.opacity(0.18) : nil)
                .contextMenu {
                    menuItems(note)
                    Button("Select") {
                        selecting = true
                        selection = [note.id]
                    }
                }
            }
        }
    }

    private func row(_ note: Note) -> some View {
        HStack(alignment: .top, spacing: 8) {
            thumbnail(note, width: note.kind == .video ? 80 : 45)
            VStack(alignment: .leading, spacing: 2) {
                Text(title(note)).font(.headline).lineLimit(2)
                if let byline = note.kind == .video ? note.info.channelName : "Channel note", !byline.isEmpty {
                    Text(byline).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(edited(note)).font(.caption).foregroundStyle(.tertiary)
                let times = selecting || reordering ? [] : Array(NoteTime.all(in: note).prefix(3))
                if !times.isEmpty {
                    HStack {
                        ForEach(times) { time in
                            Button(clock(time.seconds), systemImage: "play.fill") { play(note, at: time.seconds) }
                                .buttonStyle(.glass)
                                .controlSize(.small)
                                .hoverHelp("Play from \(clock(time.seconds))")
                                .clickable()
                        }
                    }
                }
                Text(note.text).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }

    private func thumbnail(_ note: Note, width: CGFloat) -> some View {
        AsyncImage(url: note.info.thumbnailURL) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            Color.secondary.opacity(0.2)
        }
        .frame(width: width, height: 45)
        .thumbnailShape(note.kind == .channel ? 22.5 : Design.rowThumbnailRadius)
    }

    private func title(_ note: Note) -> String {
        note.info.title ?? (note.kind == .video ? "Unknown video" : "Channel note")
    }

    private func edited(_ note: Note) -> String {
        if note.info.updatedAt == .distantPast { return note.kind == .video ? "Video" : "Channel" }
        if Date.now.timeIntervalSince(note.info.updatedAt) < 60 { return "Edited just now" }
        return "Edited \(note.info.updatedAt.formatted(.relative(presentation: .named)))"
    }

    private func detail(_ note: Note) -> some View {
        let times = NoteTime.all(in: note)
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if note.kind == .video {
                    Button { play(note, at: nil) } label: {
                        AsyncImage(url: note.info.thumbnailURL) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Color.secondary.opacity(0.2)
                        }
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .frame(maxWidth: 420)
                        .thumbnailShape()
                    }
                    .buttonStyle(.plain)
                    .hoverHelp("Play")
                    .clickable()
                }
                HStack(alignment: .top, spacing: 12) {
                    if note.kind == .channel { thumbnail(note, width: 45) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(note)).font(.title3.bold())
                        if note.kind == .video, let name = note.info.channelName, !name.isEmpty {
                            Button(name) { openChannel(note) }
                                .buttonStyle(.plain)
                                .foregroundStyle(.secondary)
                                .disabled(note.info.channelId == nil)
                                .clickable()
                        } else if let subscribers = note.info.subscriberText {
                            Text(subscribers).foregroundStyle(.secondary)
                        }
                        Text(edited(note)).font(.caption).foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 0)
                    Menu {
                        menuItems(note)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .hoverHelp("More options")
                }
                HStack {
                    if note.kind == .video {
                        Button("Resume", systemImage: "play.fill") { play(note, at: nil) }
                            .buttonStyle(.glassProminent)
                    } else {
                        Button("Open Channel", systemImage: "person.crop.circle") { openChannel(note) }
                            .buttonStyle(.glassProminent)
                    }
                    Button("Edit", systemImage: "square.and.pencil") {
                        draft = note.text
                        editing = note
                    }
                }
                if !times.isEmpty {
                    Text("Times in this note").font(.headline)
                    ForEach(times) { time in
                        Button {
                            play(note, at: time.seconds)
                        } label: {
                            HStack {
                                Text(clock(time.seconds)).monospacedDigit().foregroundStyle(.tint)
                                Text(time.label)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .clickable()
                        .hoverHelp("Play from \(clock(time.seconds))")
                    }
                }
                Text("Note").font(.headline)
                if note.kind == .video {
                    // Times in the text play from there, as on Android.
                    Text(LinkedText.attributed(note.text))
                        .textSelection(.enabled)
                        .environment(\.openURL, OpenURLAction { url in
                            guard url.scheme == LinkedText.seekScheme, let seconds = Double(url.host() ?? "")
                            else { return .systemAction }
                            play(note, at: seconds)
                            return .handled
                        })
                } else {
                    Text(LinkedText.attributed(note.text)).textSelection(.enabled)
                        .environment(\.openURL, OpenURLAction { url in
                            url.scheme == LinkedText.seekScheme ? .discarded : .systemAction
                        })
                }
            }
            .padding()
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .pageToolbar {
            if !twoPane {
                ToolbarItem(placement: .navigation) {
                    ToolbarIconButton("All notes", systemImage: "chevron.left") { openKey = nil }
                }
            }
        }
    }

    @ViewBuilder
    private func menuItems(_ note: Note) -> some View {
        Button("Copy Note") { copy(note.text) }
        if note.kind == .video && note.info.channelId != nil {
            Button("Go to Channel") { openChannel(note) }
        }
        ShareLink("Share…", item: Note.shareText([note]))
        Button("Delete", systemImage: "trash", role: .destructive) { delete([note]) }
    }

    /// Dragging a row moves it. Saved as the Custom order.
    private func reorderList(_ notes: [Note]) -> some View {
        List {
            ForEach(notes) { note in row(note) }
                .onMove { from, to in
                    var ordered = notes
                    ordered.move(fromOffsets: from, toOffset: to)
                    library.orderNotes(ordered)
                }
        }
    }

    @ViewBuilder
    private func bottomBar(_ shown: [Note]) -> some View {
        let chosen = library.data.notes.filter { selection.contains($0.id) }
        if selecting && !chosen.isEmpty {
            HStack {
                Text("\(chosen.count) selected")
                Spacer()
                Button("Delete", systemImage: "trash", role: .destructive) { delete(chosen) }
                ShareLink("Share", item: Note.shareText(chosen))
                Button("Reorder", systemImage: "arrow.up.arrow.down") {
                    // Start from the order on screen, with every note in it.
                    library.orderNotes(filter == .all && query.isEmpty ? shown : library.data.notes)
                    sort = .custom
                    filter = .all
                    query = ""
                    endSelecting()
                    reordering = true
                }
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassEffect()
            .padding(12)
        } else if !deleted.isEmpty {
            HStack {
                Text(deleted.count == 1 ? "1 note deleted" : "\(deleted.count) notes deleted")
                Button("Undo") {
                    library.restoreNotes(deleted)
                    deleted = []
                }
                .capsuleButton()
            }
            .padding(10)
            .glassEffect()
            .padding(.bottom, 8)
            .task(id: deleted.map(\.id)) {
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled { deleted = [] }
            }
        }
    }

    private func editor(_ note: Note) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(note.kind == .video ? "Note about this video" : "Note about this channel").font(.title3.bold())
            Text(title(note)).foregroundStyle(.secondary).lineLimit(1)
            TextEditor(text: $draft)
                .font(.body)
                .frame(width: 420, height: 180)
            HStack {
                Spacer()
                Button("Cancel") { editing = nil }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    library.editNote(note, to: draft)
                    editing = nil
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
    }

    private func endSelecting() {
        selecting = false
        selection = []
    }

    private func delete(_ notes: [Note]) {
        library.deleteNotes(notes)
        deleted = notes
        if notes.contains(where: { $0.id == openKey }) { openKey = nil }
        endSelecting()
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func clock(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    private func play(_ note: Note, at seconds: Double?) {
        if let seconds { playerController.start(note.targetId, at: seconds) }
        appState.open(Video(id: note.targetId, title: note.info.title ?? "",
                                   channelName: note.info.channelName ?? "", channelId: note.info.channelId,
                                   duration: note.info.duration, thumbnailURL: note.info.thumbnailURL))
    }

    private func openChannel(_ note: Note) {
        guard let id = note.info.channelId else { return }
        appState.path.append(Channel(id: id, name: note.info.channelName ?? ""))
    }
}
