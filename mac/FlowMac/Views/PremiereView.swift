import SwiftUI
import UserNotifications

/// Android's countdown for a video that hasn't started, with "Remind me". macOS delivers the
/// reminder even if Flow is closed, and clicking it opens the video.
struct PremiereView: View {
    let premiere: Premiere
    let videoID: String
    /// Asks for the video again, once it should have started.
    let started: () -> Void

    @State private var reminds = false
    @State private var note: String?

    private var identifier: String { "premiere-\(videoID)" }

    var body: some View {
        VStack(spacing: 12) {
            Text("This video is scheduled. Playback will unlock when it goes live.")
                .multilineTextAlignment(.center)
            if let start = premiere.start {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    if start > context.date {
                        Text("Starts in \(Text(start, style: .timer))").font(.title.monospacedDigit().bold())
                    } else {
                        Button("Play", systemImage: "play.fill", action: started)
                            .emptyStateButton()
                    }
                }
                Text(start.formatted(date: .complete, time: .shortened)).foregroundStyle(.secondary)
                if start > .now {
                    Button(reminds ? "Reminder set" : "Remind me", systemImage: reminds ? "bell.fill" : "bell") {
                        Task { await toggle(start) }
                    }
                }
            } else {
                Button("Check again", systemImage: "arrow.clockwise", action: started).emptyStateButton()
            }
            if let note { Text(note).font(.caption) }
        }
        .padding()
        .foregroundStyle(.white)
        .task(id: videoID) {
            let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
            reminds = pending.contains { $0.identifier == identifier }
        }
    }

    private func toggle(_ start: Date) async {
        let center = UNUserNotificationCenter.current()
        note = nil
        if reminds {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            reminds = false
            return
        }
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else {
            note = "Allow notifications for Flow in System Settings."
            return
        }
        let content = UNMutableNotificationContent()
        content.title = premiere.title
        content.body = "\(premiere.channelName) is live now"
        content.sound = .default
        // The same keys as a new-upload notification, so a click opens the video.
        content.userInfo = ["videoId": videoID, "title": premiere.title, "channel": premiere.channelName]
        let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: start)
        do {
            try await center.add(UNNotificationRequest(
                identifier: identifier, content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
            reminds = true
        } catch {
            note = error.localizedDescription
        }
    }
}
