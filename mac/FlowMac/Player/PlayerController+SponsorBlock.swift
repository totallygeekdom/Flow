import FlowCore
import AVFoundation

/// SponsorBlock: Android's rules (run by the shared engine) applied to the player.
extension PlayerController {
    /// Reads Settings > Integrations. Android's defaults: off, and on for each video when enabled.
    func applySponsorBlockSettings() {
        let defaults = UserDefaults.profile
        var actions: [String: String] = [:]
        for category in SponsorCategory.all {
            actions[category.id] = defaults.string(forKey: category.actionKey) ?? category.defaultAction
        }
        sponsorBlock.configure(
            enabled: defaults.bool(forKey: "sponsorBlockEnabled"),
            startsOff: defaults.bool(forKey: "sbStartOff"),
            actions: actions
        )
        refreshSponsorState()
    }

    var submittableSponsorCategories: [String] { sponsorBlock.submittableCategories }

    /// Sends a new segment under this install's own id, then reads the video's segments again.
    func submitSponsorSegment(start: Double, end: Double, category: String) async -> Bool {
        guard let video = info?.video else { return false }
        let defaults = UserDefaults.profile
        var userId = defaults.string(forKey: "sbUserId") ?? ""
        if userId.isEmpty {
            userId = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
            defaults.set(userId, forKey: "sbUserId")
        }
        let accepted = await sponsorBlock.submit(videoId: video.id, start: start, end: end,
                                                 category: category, userId: userId)
        if accepted, info?.video.id == video.id {
            sponsorBlock.reset()
            sponsorBlock.load(video.id)
        }
        return accepted
    }

    /// Called as the video plays: skips, mutes or announces, and keeps the button and seek bar current.
    func sponsorBlockTick() {
        guard let loaded = info, loaded.video.id == requestedID, !loaded.isLive, sponsorLookIsDue else { return }
        sponsorAskedAt = currentTime
        apply(sponsorBlock.tick(at: currentTime))
        refreshSponsorState()
    }

    /// Whether to ask the shared engine now. Asked four times a second, it held up the main
    /// thread (waiting on Kotlin's garbage collector), so away from any segment it's once a
    /// second, or at once after a jump of that much. The rules themselves stay in the engine.
    private var sponsorLookIsDue: Bool {
        // The opening, where segments have only just loaded and an intro starts at once.
        if currentTime < 10 || abs(currentTime - sponsorAskedAt) >= 1 { return true }
        return sponsorSegments.contains { currentTime > $0.start - 2 && currentTime < $0.end + 2 }
    }

    /// For a seek into a segment that's skipped automatically: where to land instead.
    func sponsorBlockTarget(for seconds: Double) -> Double {
        guard info?.isLive != true else { return seconds }
        let tick = sponsorBlock.targetForSeek(to: seconds)
        announce(tick)
        return tick.seekTo ?? seconds
    }

    func useSkipButton() {
        guard let segment = skipButtonSegment, let target = sponsorBlock.useButton(segment.id) else { return }
        jump(to: target)
        refreshSponsorState()
    }

    /// The player's SponsorBlock button: off or on for this video only.
    func toggleSponsorBlockForVideo() {
        sponsorBlock.setOffForVideo(!isSponsorBlockOffForVideo, at: currentTime)
        if isSponsorBlockOffForVideo == false { player.isMuted = false }
        refreshSponsorState()
        announce(isSponsorBlockOffForVideo ? "SponsorBlock off for this video" : "SponsorBlock on for this video")
    }

    func refreshSponsorState() {
        let segments = sponsorBlock.segments
        if segments != sponsorSegments { sponsorSegments = segments }
        let button = sponsorBlock.buttonSegment(at: currentTime, ended: hasEnded)
        if button != skipButtonSegment { skipButtonSegment = button }
        let off = sponsorBlock.isOffForVideo
        if off != isSponsorBlockOffForVideo { isSponsorBlockOffForVideo = off }
    }

    private func apply(_ tick: SponsorTick) {
        if let mute = tick.mute { player.isMuted = mute }
        if let target = tick.seekTo { jump(to: target) }
        announce(tick)
    }

    private func announce(_ tick: SponsorTick) {
        if let category = tick.skipped, UserDefaults.profile.object(forKey: "sbSkipNotice") as? Bool ?? true {
            announce("Skipped \(SponsorCategory.title(category))")
        }
        if let category = tick.notice { announce("\(SponsorCategory.title(category)) segment") }
    }
}
