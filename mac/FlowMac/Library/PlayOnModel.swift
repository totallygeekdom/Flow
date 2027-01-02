import AVFoundation
import FlowCore
import FlowShared
import Observation

/// "Play on" (Android's handoff and remote control between linked devices). The logic is Android's
/// own, in mac/SharedCore; this is the Mac's player as that logic drives it, and what the screens show.
@MainActor
@Observable
final class PlayOnModel {
    /// Read by Home's previews, which stay still meanwhile.
    private(set) static var isDrivingElsewhere = false

    /// Nil while this Mac isn't linked.
    var state: PlayOnState? {
        didSet { Self.isDrivingElsewhere = state?.driving != nil }
    }
    /// The pop-up is up, so the player keeps its controls.
    var isPanelShown = false

    @ObservationIgnored private var core: FlowPlayOn?
    @ObservationIgnored private var stopWatchingVolume: (() -> Void)?
    @ObservationIgnored private let player: PlayerController
    /// The tab that has the player, or the front one: each window and tab has its own pages.
    private var appState: AppState? { AppTabs.shared.playbackTab ?? AppTabs.shared.front }

    init(player: PlayerController) {
        self.player = player
        player.onSeek = { [weak self] in self?.core?.playerChanged(seeked: true) }
        player.playElsewhere = { [weak self] video, next in self?.queueThere(video, next: next) ?? false }
        AppState.playElsewhere = { [weak self] video in self?.playThere(video) ?? false }
    }

    func attach(to sync: SharedSync) async {
        guard core == nil else { return }
        let made = try? await sync.playOn(player: PlayOnPlayerBridge(model: self),
                                          listener: PlayOnScreenBridge(model: self))
        guard core == nil, let made else { return }
        core = made
        watchPlayer()
        stopWatchingVolume = SystemVolume.watch { [weak self] in
            Task { @MainActor in self?.core?.playerChanged(seeked: false) }
        }
    }

    func detach() {
        core?.close()
        core = nil
        state = nil
        stopWatchingVolume?()
        stopWatchingVolume = nil
    }

    /// Tells the other devices when the video, play state or queue changes.
    private func watchPlayer() {
        guard core != nil else { return }
        withObservationTracking {
            _ = (player.info?.video.id, player.isPlaying, player.queue.currentIndex, player.queue.videos.map(\.id))
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.core?.playerChanged(seeked: false)
                self?.watchPlayer()
            }
        }
    }

    func announce(_ message: String) { player.announce(message) }

    // MARK: The sheet and the bar

    func panelShown(_ shown: Bool) {
        isPanelShown = shown
        core?.sheetShown(shown: shown)
    }

    func pick(_ did: String) { core?.pick(did: did) }
    func control(_ command: String, volume: Int = 0) { core?.control(cmd: command, volume: Int32(volume)) }
    func controlElsewhere(_ command: String) { core?.controlElsewhere(cmd: command) }
    func driveOffered() { core?.driveOffered() }
    func playOfferedHere() { core?.playOfferedHere() }
    func closeOffered() { core?.closeOffered() }
    /// "always", "once" or "decline".
    func answer(_ answer: String) { core?.answer(answer: answer) }

    // MARK: While this Mac drives another device

    private var isDriving: Bool { core?.isDriving ?? false }

    /// A video you opened goes to the driven device, with the playlist it was opened from.
    private func playThere(_ video: FlowCore.Video) -> Bool {
        guard isDriving else { return false }
        // A file on this Mac plays here, which ends driving another device.
        guard !LocalMedia.isLocal(video.id) else {
            core?.stopDriving()
            return false
        }
        let queued = player.queue.videos.map(\.id)
        if player.queue.currentId == video.id, queued.count > 1, let index = queued.firstIndex(of: video.id) {
            core?.playThere(ids: queued, index: Int32(index))
            player.queue.clear()
        } else {
            core?.playThere(ids: [video.id], index: 0)
        }
        return true
    }

    private func queueThere(_ video: FlowCore.Video, next: Bool) -> Bool {
        guard isDriving, !LocalMedia.isLocal(video.id) else { return false }
        core?.queueThere(videoId: video.id, next: next)
        return true
    }

    // MARK: What another device asks of this Mac's player

    func snapshot() -> PlayOnSnapshot {
        // As on Android, a Short isn't reported; nor is a file only this Mac has.
        let video = player.loopsCurrentVideo ? nil : player.info?.video
        let shown = video.flatMap { LocalMedia.isLocal($0.id) ? nil : $0 }
        return PlayOnSnapshot(
            videoId: shown?.id,
            title: shown?.title ?? "",
            channel: shown?.channelName ?? "",
            positionMs: Int64(max(player.currentTime, 0) * 1000),
            durationMs: Int64(max(player.duration, 0) * 1000),
            playing: player.isPlaying,
            volume: Int32(SystemVolume.percent()),
            queue: shown == nil ? [] : player.queue.videos.map(\.id),
            queueIndex: Int32(player.queue.currentIndex))
    }

    private static func video(_ video: PlayOnVideo) -> FlowCore.Video {
        FlowCore.Video(id: video.id, title: video.title, channelName: video.channel,
              thumbnailURL: URL(string: "https://i.ytimg.com/vi/\(video.id)/hqdefault.jpg"))
    }

    /// Opens the video's page as a clicked link would, after any unlock.
    func open(_ asked: PlayOnVideo) async -> Bool {
        while AppLock.shared.locked {
            try? await Task.sleep(for: .milliseconds(250))
        }
        let video = Self.video(asked)
        appState?.open(video)
        // With no window showing, no page starts it.
        try? await Task.sleep(for: .milliseconds(500))
        if player.requestedID != video.id { Task { await player.play(video) } }
        return true
    }

    func isReady(_ videoId: String) -> Bool {
        player.info?.video.id == videoId && player.player.currentItem?.status == .readyToPlay
    }

    func setQueue(_ videos: [PlayOnVideo], index: Int, startPlayback: Bool) {
        let start = player.queue.set(videos.map(Self.video), startIndex: index, title: nil, shuffle: false)
        if startPlayback, let start { appState?.open(start) }
    }

    func unnamedUpcoming() -> [String] {
        let index = player.queue.currentIndex
        return [index, index + 1]
            .filter { player.queue.videos.indices.contains($0) && player.queue.videos[$0].title.isEmpty }
            .map { player.queue.videos[$0].id }
    }

    func name(_ video: PlayOnVideo) { player.queue.name(video.id, title: video.title, channel: video.channel) }

    func play() {
        if player.player.rate == 0 { player.togglePlayPause() }
    }

    func pause() { player.player.pause() }
    func seek(seconds: Double) { player.jump(to: seconds) }
    func next() { player.playNextVideo() }
    func previous() { player.playPreviousVideo() }

    /// Another device took over: the video closes, so the bar for that device takes its place.
    func letGo() {
        appState?.closeVideoPage()
        player.stop()
    }
}
