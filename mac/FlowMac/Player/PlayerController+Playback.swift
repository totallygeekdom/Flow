import AVFoundation
import AppKit
import FlowCore

/// A running sleep timer. No `fireAt` means it stops when the video ends.
struct SleepTimerState: Equatable {
    var fireAt: Date?
    var closeApp: Bool
}

/// The "Up next" count before autoplay moves on.
struct AutoplayCountdown: Equatable {
    let next: Video
    let total: Int
    var remaining: Int
}

/// Android's playback behaviours: speed memory, sleep timer, autoplay delay, rewind on resume
/// and pause when muted. Each is a setting with Android's default.
extension PlayerController {
    // MARK: Speed

    /// Android's speeds, or your own when "Custom speed presets" is on.
    static var rateOptions: [Float] {
        let standard: [Float] = [0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3, 3.5, 4]
        guard UserDefaults.profile.bool(forKey: "customSpeedsEnabled") else { return standard }
        let custom = speedPresets(UserDefaults.profile.string(forKey: "customSpeedPresets") ?? "")
        return custom.isEmpty ? standard : custom
    }

    /// Reads a list like "0.8, 1, 2.2".
    static func speedPresets(_ text: String) -> [Float] {
        let speeds = text.split(separator: ",")
            .compactMap { Float($0.trimmingCharacters(in: .whitespaces)) }
            .filter { $0 >= 0.1 && $0 <= 10 }
        return Set(speeds).sorted()
    }

    /// The speed you picked for the video that's playing.
    func chooseSpeed(_ speed: Float) {
        rate = speed
        speedBeforeOverride = nil
        let defaults = UserDefaults.profile
        if defaults.bool(forKey: "rememberPlaybackSpeed") { defaults.set(Double(speed), forKey: "playbackSpeed") }
        if defaults.bool(forKey: "speedPerChannel"), let channel = info?.video.channelId, !channel.isEmpty {
            var speeds = defaults.dictionary(forKey: "channelPlaybackSpeeds") as? [String: Double] ?? [:]
            speeds[channel] = Double(speed)
            defaults.set(speeds, forKey: "channelPlaybackSpeeds")
        }
    }

    /// As a video starts: the channel's speed, else the remembered one, else leave it.
    func applyStartSpeed(channelId: String?) {
        let defaults = UserDefaults.profile
        let speeds = defaults.dictionary(forKey: "channelPlaybackSpeeds") as? [String: Double]
        if defaults.bool(forKey: "speedPerChannel"), let channelId, let speed = speeds?[channelId] {
            if speedBeforeOverride == nil { speedBeforeOverride = rate }
            rate = Float(speed)
            return
        }
        if let before = speedBeforeOverride {
            rate = before
            speedBeforeOverride = nil
        }
        if defaults.bool(forKey: "rememberPlaybackSpeed") {
            rate = Float(defaults.object(forKey: "playbackSpeed") as? Double ?? 1)
        }
    }

    // MARK: Sleep timer

    func startSleepTimer(minutes: Int, closeApp: Bool) {
        sleepTask?.cancel()
        sleepTimer = SleepTimerState(fireAt: Date().addingTimeInterval(Double(minutes) * 60), closeApp: closeApp)
        sleepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(minutes * 60))
            guard !Task.isCancelled else { return }
            self?.fireSleepTimer()
        }
    }

    func startSleepTimerAtEndOfVideo(closeApp: Bool) {
        sleepTask?.cancel()
        sleepTimer = SleepTimerState(fireAt: nil, closeApp: closeApp)
    }

    func cancelSleepTimer() {
        sleepTask?.cancel()
        sleepTimer = nil
    }

    func fireSleepTimer() {
        let closeApp = sleepTimer?.closeApp == true
        cancelSleepTimer()
        if closeApp { NSApp.terminate(nil) } else { player.pause() }
    }

    // MARK: Autoplay delay

    /// Counts down before `next` when "Autoplay delay" is set. Returns false to move on at once.
    func startCountdown(to next: Video) -> Bool {
        let total = min(max(UserDefaults.profile.integer(forKey: "autoplayCountdownSeconds"), 0), 30)
        guard total > 0 else { return false }
        countdownTask?.cancel()
        countdown = AutoplayCountdown(next: next, total: total, remaining: total)
        countdownTask = Task { [weak self] in
            for remaining in stride(from: total - 1, through: 0, by: -1) {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.countdown?.remaining = remaining
            }
            self?.skipCountdown()
        }
        return true
    }

    func cancelCountdown() {
        countdownTask?.cancel()
        if countdown != nil { countdown = nil }
    }

    func skipCountdown() {
        guard countdown != nil else { return }
        cancelCountdown()
        performAutoAdvance()
    }

    func restartFromCountdown() {
        cancelCountdown()
        seek(to: 0)
        togglePlayPause()
    }

    // MARK: Rewind on resume, pause when muted

    /// Called whenever the video starts or stops.
    func playbackChanged(playing: Bool) {
        guard !loopsCurrentVideo else { return }
        if !playing {
            if !hasEnded, pausedAt == nil { pausedAt = Date() }
            return
        }
        pausedForMute = false
        guard let since = pausedAt else { return }
        pausedAt = nil
        let defaults = UserDefaults.profile
        let rewind = UserDefaults.standard.integer(forKey: "resumeRewindSeconds")
        let minimum = UserDefaults.standard.object(forKey: "resumeRewindMinPauseSeconds") as? Int ?? 30
        guard rewind > 0, info?.isLive != true, Date().timeIntervalSince(since) >= Double(minimum) else { return }
        jump(to: max(currentTime - Double(rewind), 0))
    }

    func volumeChanged() {
        if volume == 0, isPlaying, UserDefaults.standard.bool(forKey: "pauseVideoWhenMuted") {
            player.pause()
            pausedForMute = true
        } else if volume > 0, pausedForMute {
            pausedForMute = false
            // Muting isn't a pause you made, so there's nothing to rewind.
            pausedAt = nil
            togglePlayPause()
        }
    }
}
