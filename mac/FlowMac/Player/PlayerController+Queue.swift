import Foundation
import FlowCore

/// Queue playback, as Android's player does it (`EnhancedPlayerManager`'s queue section).
extension PlayerController {
    /// Settings > Player & playback > Autoplay queued videos (Android's default: on).
    static var queueAutoplay: Bool {
        UserDefaults.standard.object(forKey: "queueAutoplayEnabled") as? Bool ?? true
    }

    var canPlayNext: Bool { queue.hasNext || upNext != nil }
    var canPlayPrevious: Bool { queue.hasPrevious || queue.canGoBackInHistory }

    /// The Next button: the queue's next video, or the first related one.
    func playNextVideo() {
        nudges[.next, default: 0] += 1
        nudgedAt[.next] = .now
        if queue.hasNext {
            Task { await playNextInQueue() }
        } else if let next = upNext {
            openVideo(next, keepingQueue: false)
        }
    }

    /// The Previous button: back in the queue, or else to the video you watched before this one.
    func playPreviousVideo() {
        nudges[.previous, default: 0] += 1
        nudgedAt[.previous] = .now
        if let video = queue.movePrevious() {
            openVideo(video, keepingQueue: true)
        } else if let video = queue.previousInHistory() {
            openVideo(video, keepingQueue: false)
        }
    }

    /// A video played to its end. A queue comes first; related autoplay only once it has run out.
    func advanceAfterEnd() {
        // With "Autoplay delay" set, count down first.
        var next: Video?
        if queue.hasNext {
            let index = queue.nextShownIndex ?? -1
            if Self.queueAutoplay, queue.videos.indices.contains(index) { next = queue.videos[index] }
        } else if autoplay {
            next = upNext
        }
        if let next, startCountdown(to: next) { return }
        performAutoAdvance()
    }

    func performAutoAdvance() {
        if queue.hasNext {
            // Manual Next still works with queue autoplay off.
            if Self.queueAutoplay { Task { await playNextInQueue() } }
        } else if autoplay, let next = upNext {
            openVideo(next, keepingQueue: true)
        }
    }

    func playNextInQueue() async {
        guard let next = await queue.advance() else { return }
        openVideo(next, keepingQueue: true)
    }

    /// A row of the queue panel.
    func playQueueVideo(at index: Int) {
        guard index != queue.currentIndex, let video = queue.move(to: index) else { return }
        openVideo(video, keepingQueue: true)
    }

    func addToQueueNext(_ video: Video) {
        if playElsewhere?(video, true) == true { return }
        let start = queue.playNext(video, playing: nowPlaying)
        announce("Will play next")
        if let start { openVideo(start, keepingQueue: true) }
    }

    func addToQueue(_ video: Video) {
        if playElsewhere?(video, false) == true { return }
        let start = queue.add(video, playing: nowPlaying)
        announce("Added to queue")
        if let start { openVideo(start, keepingQueue: true) }
    }

    func removeFromQueue(at index: Int) {
        if let undo = queue.remove(at: index) { announce("Removed from queue", undo: undo) }
    }

    var repeatMode: PlaybackQueue.Repeat {
        isLooping ? .one : queue.isLooping ? .all : .off
    }

    /// Off, then the whole queue, then this video, then off again.
    func cycleRepeatMode() {
        let next: PlaybackQueue.Repeat = switch repeatMode {
        case .off: .all
        case .all: .one
        case .one: .off
        }
        isLooping = next == .one
        queue.setLooping(next == .all)
    }

    /// Shows a short message at the bottom of the window, with Undo if there's something to undo.
    func announce(_ text: String, undo: (() -> Void)? = nil) {
        let notice = PlayerNotice(text: text, undo: undo)
        self.notice = notice
        Task {
            try? await Task.sleep(for: .seconds(undo == nil ? 2 : 5))
            if self.notice?.id == notice.id { self.notice = nil }
        }
    }

    /// Opens `video` the way autoplay does: on the video page if you're on it, else in the mini player.
    private func openVideo(_ video: Video, keepingQueue: Bool) {
        if video.id == info?.video.id {
            seek(to: 0)
            player.rate = rate
            return
        }
        if keepingQueue { advancingTo = video.id }
        // With the main window hidden there's no page to swap: just play it.
        if isSoundOnly {
            Task { await play(video) }
        } else {
            autoplayRequest = video
        }
    }
}

struct PlayerNotice: Identifiable {
    let id = UUID()
    let text: String
    var undo: (() -> Void)?
}
