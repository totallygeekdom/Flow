import AppKit
import FlowCore
import FlowShared
import UserNotifications

/// Android's notification bell, its notifications list and its new-upload check, worked out by
/// the shared code. Android checks in the background; the Mac checks while Flow is open.
@MainActor
@Observable
final class NotificationsModel: NSObject, UNUserNotificationCenterDelegate {
    struct Item: Identifiable, Hashable {
        var id: Int32
        var videoId: String
        var title: String
        var channelName: String
        var thumbnailURL: URL?
        var date: Foundation.Date
        var isRead: Bool
        var type: String
    }

    private(set) var items: [Item] = []
    private(set) var unreadCount = 0
    /// The channels with the bell on.
    private(set) var belled: Set<String> = []
    /// A clicked macOS notification's video, for the window to open.
    var videoToOpen: CoreVideo?
    /// Where finished uploads of channels set to "Download new uploads" go.
    var onNewDownloads: (([CoreVideo]) -> Void)?

    private var engine: FlowSubscriptions { FlowSubscriptions.shared }
    private let subscriptions: SubscriptionsModel
    private var rows: [Int32: SharedNotification] = [:]
    private var observer: SharedSubscriptionsObserver?
    private var checking = false

    init(subscriptions: SubscriptionsModel) {
        self.subscriptions = subscriptions
        super.init()
        UNUserNotificationCenter.current().delegate = self
        observer = engine.observeNotifications { [weak self] state in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.apply(state) } }
        }
    }

    private func apply(_ state: SharedNotificationsState) {
        rows = Dictionary(state.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        items = state.items.map {
            Item(id: $0.id, videoId: $0.videoId, title: $0.title, channelName: $0.channelName,
                 thumbnailURL: URL(string: $0.thumbnailUrl),
                 date: Date(timeIntervalSince1970: Double($0.timestampMs) / 1_000),
                 isRead: $0.isRead, type: $0.type)
        }
        unreadCount = Int(state.unreadCount)
        belled = Set(state.belledChannelIds)
    }

    // MARK: The bell

    func setBell(_ channelId: String, _ enabled: Bool) {
        if !enabled { cancelStartAlerts(channelId) }
        Task {
            if enabled { await askPermission() }
            await subscriptions.handedOver()
            try? await engine.setChannelBell(channelId: channelId, enabled: enabled)
        }
    }

    private func askPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    // MARK: Checking for new uploads

    /// Runs the check whenever it is due, for as long as the app is open.
    func keepChecking() async {
        while !Task.isCancelled {
            let defaults = UserDefaults.standard
            let minutes = defaults.object(forKey: "subscriptionCheckIntervalMinutes") as? Int ?? 360
            let last = defaults.double(forKey: "lastSubscriptionCheck")
            if Date().timeIntervalSince1970 - last >= Double(minutes * 60) { await check() }
            try? await Task.sleep(for: .seconds(60))
        }
    }

    func check() async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        await subscriptions.handedOver()
        do {
            let result = try await engine.checkForNewUploads { start in
                let date = Date(timeIntervalSince1970: start.doubleValue / 1_000)
                let today = Calendar.current.isDateInToday(date)
                return date.formatted(date: today ? .omitted : .numeric, time: .shortened)
            }
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastSubscriptionCheck")
            for notice in result.notices { await post(notice) }
            for alert in result.startAlerts { await queue(alert) }
            if !result.downloads.isEmpty { onNewDownloads?(result.downloads.map(SharedEngine.video(from:))) }
        } catch {
            print("Notifications: the new-upload check failed: \(error)")
        }
    }

    private func post(_ notice: SharedNotice) async {
        let content = UNMutableNotificationContent()
        content.title = notice.channelName
        content.body = notice.text
        content.threadIdentifier = "new_videos"
        content.userInfo = [
            "videoId": notice.videoId, "title": notice.title,
            "channel": notice.channelName, "thumbnail": notice.thumbnailUrl,
        ]
        if let picture = await Self.picture(notice.thumbnailUrl, id: notice.videoId) {
            content.attachments = [picture]
        }
        try? await UNUserNotificationCenter.current()
            .add(UNNotificationRequest(identifier: notice.videoId, content: content, trigger: nil))
    }

    /// Android's alert for when a held-back stream or premiere starts. macOS delivers it, even
    /// with Flow closed. A "Remind me" you set yourself is left alone.
    private func queue(_ alert: SharedStartAlert) async {
        let center = UNUserNotificationCenter.current()
        let identifier = "premiere-\(alert.videoId)"
        let start = Date(timeIntervalSince1970: Double(alert.startMs) / 1_000)
        guard start > .now, !(await center.pendingNotificationRequests()).contains(where: {
            $0.identifier == identifier && $0.content.userInfo["bellChannel"] == nil
        }) else { return }
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = "\(alert.channelName) is live now"
        content.sound = .default
        content.userInfo = [
            "videoId": alert.videoId, "title": alert.title, "channel": alert.channelName,
            "bellChannel": alert.channelId, "isStream": alert.isStream,
        ]
        let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: start)
        try? await center.add(UNNotificationRequest(
            identifier: identifier, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
    }

    /// Takes back the queued start alerts of a channel, or only its streams'.
    func cancelStartAlerts(_ channelId: String, streamsOnly: Bool = false) {
        Task {
            let center = UNUserNotificationCenter.current()
            let queued = await center.pendingNotificationRequests().filter {
                $0.content.userInfo["bellChannel"] as? String == channelId
                    && (!streamsOnly || $0.content.userInfo["isStream"] as? Bool == true)
            }
            center.removePendingNotificationRequests(withIdentifiers: queued.map(\.identifier))
        }
    }

    /// The channels whose bell leaves out Shorts, or live streams.
    static let mutedShortsKey = "notifMutedShorts", mutedLiveKey = "notifMutedLive"

    static func isMuted(_ channelId: String, _ key: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: key) ?? []).contains(channelId)
    }

    func setMuted(_ channelId: String, _ key: String, _ muted: Bool) {
        var channels = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        if muted { channels.insert(channelId) } else { channels.remove(channelId) }
        UserDefaults.standard.set(channels.sorted(), forKey: key)
        if muted && key == Self.mutedLiveKey { cancelStartAlerts(channelId, streamsOnly: true) }
    }

    private static func picture(_ address: String, id: String) async -> UNNotificationAttachment? {
        guard let url = URL(string: address), let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("notification-\(id).jpg")
        do {
            try data.write(to: file)
            return try UNNotificationAttachment(identifier: id, url: file)
        } catch {
            return nil
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let info = response.notification.request.content.userInfo
        // A finished download's notification shows its file.
        if let path = info["path"] as? String {
            await MainActor.run { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
            return
        }
        guard let videoId = info["videoId"] as? String else { return }
        let title = info["title"] as? String ?? ""
        let channel = info["channel"] as? String ?? ""
        let thumbnail = info["thumbnail"] as? String ?? ""
        await open(videoId: videoId, title: title, channel: channel, thumbnail: thumbnail)
    }

    private func open(videoId: String, title: String, channel: String, thumbnail: String) async {
        NSApplication.shared.activate()
        videoToOpen = await video(videoId, title: title, channel: channel, thumbnail: URL(string: thumbnail))
    }

    // MARK: The list

    /// The feed's copy carries the channel and length a notification never stored.
    func video(for item: Item) async -> CoreVideo {
        await video(item.videoId, title: item.title, channel: item.channelName, thumbnail: item.thumbnailURL)
    }

    private func video(_ id: String, title: String, channel: String, thumbnail: URL?) async -> CoreVideo {
        if let stored = try? await engine.notificationVideo(videoId: id) {
            return SharedEngine.video(from: stored.video)
        }
        return CoreVideo(id: id, title: title, channelName: channel, thumbnailURL: thumbnail)
    }

    /// Clears the badge and brings the feed up to date, which lists new uploads here.
    func opened() async {
        try? await engine.markNotificationsRead()
        _ = await subscriptions.refresh()
    }

    /// Returns what was removed, for Undo.
    func delete(_ removed: [Item]) -> [SharedNotification] {
        let shared = removed.compactMap { rows[$0.id] }
        Task { try? await engine.deleteNotifications(rows: shared) }
        return shared
    }

    func restore(_ removed: [SharedNotification]) {
        Task { try? await engine.restoreNotifications(rows: removed) }
    }

    func clear() {
        Task { try? await engine.clearNotifications() }
    }
}
