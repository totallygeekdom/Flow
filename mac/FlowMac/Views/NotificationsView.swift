import SwiftUI
import FlowCore
import FlowShared

/// The toolbar's bell, with the number of unread notifications. It opens the list in a popover.
struct NotificationsButton: View {
    @Environment(AppState.self) private var appState
    @Environment(NotificationsModel.self) private var notifications
    @Environment(LibraryModel.self) private var library
    @Environment(DownloadManager.self) private var downloads
    @Environment(PlayerController.self) private var player
    @State private var isOpen = false

    var body: some View {
        let unread = notifications.unreadCount
        Button {
            isOpen.toggle()
        } label: {
            Image(systemName: "bell")
                .overlay(alignment: .topTrailing) {
                    if unread > 0 {
                        Text(unread > 9 ? "9+" : "\(unread)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 3)
                            .background(.red, in: Capsule())
                            .offset(x: 7, y: -6)
                    }
                }
        }
        .tooltip("Notifications")
        .popover(isPresented: $isOpen, arrowEdge: .bottom) {
            NotificationsPanel(close: { isOpen = false })
                .environment(appState)
                .environment(notifications)
                .environment(library)
                .environment(downloads)
                .environment(player)
        }
        // A clicked macOS notification opens its video, so the list gets out of the way.
        .onChange(of: notifications.videoToOpen) { _, video in
            if video != nil { isOpen = false }
        }
    }
}

/// Android's notifications list: New, Today, Yesterday, Last 7 days, Earlier, with a channel's
/// uploads gathered into one row.
private struct NotificationsPanel: View {
    let close: () -> Void

    private typealias Item = NotificationsModel.Item

    private enum Bucket: Int, CaseIterable {
        case new, today, yesterday, lastWeek, earlier

        var title: String {
            switch self {
            case .new: "New"
            case .today: "Today"
            case .yesterday: "Yesterday"
            case .lastWeek: "Last 7 days"
            case .earlier: "Earlier"
            }
        }
    }

    private struct Line: Identifiable {
        var id: String
        var items: [Item]
    }

    @Environment(AppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(NotificationsModel.self) private var notifications
    @Environment(DownloadManager.self) private var downloads
    /// What was unread when the list opened; it stays marked new for the visit.
    @State private var newIds: Set<Int32>?
    @State private var expanded: Set<String> = []
    @State private var removed: [SharedNotification] = []
    @State private var confirmClear = false
    @State private var message: String?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if confirmClear {
                clearConfirmation
            } else if notifications.items.isEmpty {
                ContentUnavailableView {
                    Label("Peace and quiet", systemImage: "bell")
                } description: {
                    Text("You're all caught up! New updates from your subscriptions will appear here.")
                } actions: {
                    settingsLink { Text("Notification settings") }
                }
                .frame(maxHeight: .infinity)
            } else {
                list
            }
        }
        .frame(width: 440, height: 540)
        .overlay(alignment: .bottom) { banner }
        .task {
            if newIds == nil {
                newIds = Set(notifications.items.filter { !$0.isRead }.map(\.id))
            }
            await notifications.opened()
        }
        // A right-click menu can ask for a sheet or a name, which the main window shows.
        .onChange(of: needsWindow) { _, needed in
            if needed { close() }
        }
    }

    private var needsWindow: Bool {
        library.detailsVideo != nil || library.collaboratorRequest != nil || library.aiReportVideo != nil
            || library.noteChannel != nil || library.newGroupChannel != nil || library.nameRequest != nil
            || downloads.sheetVideo != nil
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("Notifications").font(.headline)
            Spacer()
            settingsLink { Image(systemName: "gearshape") }
                .tooltip("Notification settings")
            if !notifications.items.isEmpty {
                IconButton("Clear all notifications", systemImage: "trash") { confirmClear = true }
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// Opens Settings on its Notifications page, as Android's gear does.
    private func settingsLink<Content: View>(@ViewBuilder label: () -> Content) -> some View {
        SettingsLink(label: label)
            .simultaneousGesture(TapGesture().onEnded {
                UserDefaults.standard.set(SettingsPage.notifications.id, forKey: "settingsPage")
            })
    }

    /// Asked inside the popover: a separate dialog can close the popover under it.
    private var clearConfirmation: some View {
        VStack(spacing: 12) {
            Text("Clear all notifications?").font(.headline)
            Text(notifications.items.count == 1 ? "1 notification will be removed." : "\(notifications.items.count) notifications will be removed.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Cancel", role: .cancel) { confirmClear = false }
                    .buttonStyle(.glass)
                    .keyboardShortcut(.cancelAction)
                Button("Clear all", role: .destructive) {
                    removed = []
                    notifications.clear()
                    confirmClear = false
                }
                .buttonStyle(.glassProminent)
                .tint(.red)
            }
            .buttonBorderShape(.capsule)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        List {
            ForEach(Bucket.allCases, id: \.self) { bucket in
                let lines = lines(in: bucket)
                if !lines.isEmpty {
                    Section(bucket.title) {
                        ForEach(lines) { line in
                            if line.items.count > 1 {
                                group(line, bucket)
                            } else if let item = line.items.first {
                                row(item, bucket)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder
    private var banner: some View {
        if !removed.isEmpty || message != nil {
            HStack(spacing: 16) {
                if let message {
                    Text(message)
                } else {
                    Text(removed.count == 1 ? "Notification removed" : "\(removed.count) notifications removed")
                    Button("Undo") {
                        notifications.restore(removed)
                        removed = []
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: Capsule())
            .padding()
            .task(id: "\(removed.count)\(message ?? "")") {
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled {
                    removed = []
                    message = nil
                }
            }
        }
    }

    private func bucket(of item: Item) -> Bucket {
        if newIds?.contains(item.id) == true { return .new }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let day = calendar.startOfDay(for: item.date)
        let age = calendar.dateComponents([.day], from: day, to: today).day ?? 0
        return age <= 0 ? .today : age == 1 ? .yesterday : age <= 6 ? .lastWeek : .earlier
    }

    /// A channel's new uploads, two or more, become one line where its newest one was.
    private func lines(in bucket: Bucket) -> [Line] {
        let items = notifications.items.filter { self.bucket(of: $0) == bucket }
        func groups(_ item: Item) -> Bool { item.type == "NEW_VIDEO" && !item.channelName.isEmpty }
        let uploads = Dictionary(grouping: items.filter(groups), by: \.channelName)
        var placed: Set<String> = []
        return items.compactMap { item in
            guard groups(item), let siblings = uploads[item.channelName], siblings.count > 1 else {
                return Line(id: "n\(item.id)", items: [item])
            }
            guard placed.insert(item.channelName).inserted else { return nil }
            return Line(id: "c:\(bucket.rawValue):\(item.channelName)", items: siblings)
        }
    }

    private func time(_ date: Foundation.Date, _ bucket: Bucket) -> String {
        let age = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date),
                                                  to: Calendar.current.startOfDay(for: Foundation.Date())).day ?? 0
        if bucket == .new || age <= 0 { return date.formatted(.relative(presentation: .named)) }
        if age == 1 { return date.formatted(date: .omitted, time: .shortened) }
        if age <= 6 { return date.formatted(.dateTime.weekday(.wide)) }
        return date.formatted(date: .abbreviated, time: .omitted)
    }

    private func group(_ line: Line, _ bucket: Bucket) -> some View {
        DisclosureGroup(isExpanded: Binding(
            get: { expanded.contains(line.id) },
            set: { if $0 { expanded.insert(line.id) } else { expanded.remove(line.id) } }
        )) {
            ForEach(line.items) { row($0, bucket) }
        } label: {
            HStack(spacing: 12) {
                thumbnail(line.items[0].thumbnailURL)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(line.items.count) new videos").font(.body.weight(bucket == .new ? .semibold : .regular))
                    meta(line.items[0], bucket)
                }
                Spacer()
                IconButton("Remove", systemImage: "xmark") { removed = notifications.delete(line.items) }
                    .buttonStyle(.borderless)
            }
            .contentShape(Rectangle())
            .contextMenu { Button("Delete") { removed = notifications.delete(line.items) } }
        }
    }

    private func meta(_ item: Item, _ bucket: Bucket) -> some View {
        HStack(spacing: 6) {
            if bucket == .new {
                Circle().fill(.tint).frame(width: 7, height: 7).accessibilityLabel("New")
            }
            Text("\(item.channelName) · \(time(item.date, bucket))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private func row(_ item: Item, _ bucket: Bucket) -> some View {
        HStack(spacing: 10) {
            Button {
                close()
                Task { appState.path.append(await notifications.video(for: item)) }
            } label: {
                HStack(spacing: 12) {
                    thumbnail(item.thumbnailURL)
                    VStack(alignment: .leading, spacing: 3) {
                        VideoTitle(videoId: item.videoId, fallback: item.title)
                            .font(.body.weight(bucket == .new ? .semibold : .regular))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        meta(item, bucket)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .clickable()
            IconButton("Save to Watch Later", systemImage: "clock") { save(item) }
                .buttonStyle(.borderless)
            IconButton("Remove", systemImage: "xmark") { removed = notifications.delete([item]) }
                .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
        .modifier(NotificationMenu(
            item: item,
            openChannel: { channel in
                close()
                appState.path.append(channel)
            },
            delete: { removed = notifications.delete([item]) }
        ))
        .swipeActions(edge: .trailing) {
            Button("Delete", role: .destructive) { removed = notifications.delete([item]) }
        }
        .swipeActions(edge: .leading) {
            Button("Watch Later") { save(item) }
        }
    }

    private func save(_ item: Item) {
        Task {
            let video = await notifications.video(for: item)
            removed = []
            if library.isInWatchLater(video) {
                message = "Already in Watch Later"
            } else {
                library.toggleWatchLater(video)
                message = "Added to Watch Later"
            }
        }
    }

    private func thumbnail(_ url: URL?) -> some View {
        AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Color.secondary.opacity(0.2) }
            .frame(width: 96, height: 54)
            .thumbnailShape(Design.rowThumbnailRadius)
    }
}

/// Android's long press: the video's usual actions, with Delete at the end.
private struct NotificationMenu: ViewModifier {
    let item: NotificationsModel.Item
    let openChannel: (CoreChannel) -> Void
    let delete: () -> Void

    @Environment(NotificationsModel.self) private var notifications
    /// The feed's copy, which knows the channel and length the notification doesn't.
    @State private var stored: CoreVideo?

    func body(content: Content) -> some View {
        content
            .contextMenu {
                VideoMenuItems(video: stored ?? CoreVideo(id: item.videoId, title: item.title,
                                                          channelName: item.channelName, thumbnailURL: item.thumbnailURL)) {
                    Button("Delete", systemImage: "trash", role: .destructive, action: delete)
                }
                .environment(\.openChannel, openChannel)
            }
            .task(id: item.videoId) { stored = await notifications.video(for: item) }
    }
}
