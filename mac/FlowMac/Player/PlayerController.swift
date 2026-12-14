import AVFoundation
import MediaPlayer
import FlowCore

/// Owns the one `AVPlayer` the app uses and everything about what's playing.
///
/// `@MainActor` means all of this runs on the main thread, which SwiftUI and
/// AVKit both expect. Network calls still happen in the background because
/// `await InnerTube.shared...` hops off the main thread while it waits.
@MainActor
@Observable
final class PlayerController {
    let player = AVPlayer()

    private(set) var info: PlayerInfo?
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    private(set) var isPlaying = false

    private var timeObserver: Any?
    private var rateObserver: NSKeyValueObservation?

    init() {
        setUpRemoteCommands()
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 1, preferredTimescale: 1),
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateNowPlayingTime() }
        }
        rateObserver = player.observe(\.rate) { [weak self] player, _ in
            let playing = player.rate != 0
            Task { @MainActor in
                self?.isPlaying = playing
                self?.updateNowPlayingTime()
            }
        }
    }

    // MARK: Loading

    /// Fetches stream URLs for `video` and starts playing it.
    func play(_ video: Video) async {
        if info?.video.id == video.id, player.currentItem != nil { return }

        isLoading = true
        errorMessage = nil
        player.pause()
        defer { isLoading = false }

        do {
            let info = try await InnerTube.shared.player(videoId: video.id)
            guard let source = info.bestSource(maxHeight: Self.preferredMaxHeight) else {
                throw InnerTubeError.noPlayableStream
            }
            let item = try await Self.makeItem(for: source, fallback: info)
            // HLS picks its own quality as bandwidth allows; this caps it at the setting.
            let maxHeight = Double(Self.preferredMaxHeight)
            item.preferredMaximumResolution = CGSize(width: maxHeight * 16 / 9, height: maxHeight)
            self.info = info
            player.replaceCurrentItem(with: item)
            player.play()
            updateNowPlayingInfo()
        } catch is CancellationError {
            // The user navigated away before loading finished. Nothing to report.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Reads the "Preferred quality" setting ("1080p" -> 1080).
    private static var preferredMaxHeight: Int {
        let setting = UserDefaults.standard.string(forKey: "preferredQuality") ?? "1080p"
        return Int(setting.dropLast()) ?? 1080
    }

    /// YouTube's stream servers expect the same user agent that asked for the URLs.
    private static func asset(for url: URL) -> AVURLAsset {
        AVURLAsset(url: url, options: [
            "AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": ClientProfile.visionOS.userAgent],
        ])
    }

    private static func makeItem(for source: PlaybackSource, fallback info: PlayerInfo) async throws -> AVPlayerItem {
        switch source {
        case .hls(let url):
            return AVPlayerItem(asset: asset(for: url))
        case .muxed(let format):
            return AVPlayerItem(asset: asset(for: format.url))
        case .separate(let videoFormat, let audioFormat):
            do {
                return AVPlayerItem(asset: try await combine(video: videoFormat.url, audio: audioFormat.url))
            } catch {
                // If AVFoundation can't stitch the two streams, fall back to the single 360p file.
                guard let muxed = info.bestMuxed else { throw error }
                return AVPlayerItem(asset: asset(for: muxed.url))
            }
        }
    }

    /// YouTube sends HD video and audio as two separate files. An
    /// `AVMutableComposition` lays both tracks on one timeline so AVPlayer
    /// plays them as a single item.
    private static func combine(video videoURL: URL, audio audioURL: URL) async throws -> AVComposition {
        let videoAsset = asset(for: videoURL)
        let audioAsset = asset(for: audioURL)
        async let videoTracks = videoAsset.loadTracks(withMediaType: .video)
        async let audioTracks = audioAsset.loadTracks(withMediaType: .audio)
        async let videoDuration = videoAsset.load(.duration)

        guard let videoTrack = try await videoTracks.first,
              let audioTrack = try await audioTracks.first else {
            throw InnerTubeError.noPlayableStream
        }
        let range = CMTimeRange(start: .zero, duration: try await videoDuration)

        let composition = AVMutableComposition()
        try composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)?
            .insertTimeRange(range, of: videoTrack, at: .zero)
        try composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?
            .insertTimeRange(range, of: audioTrack, at: .zero)
        return composition
    }

    // MARK: Controls

    func togglePlayPause() {
        guard player.currentItem != nil else { return }
        if player.rate == 0 { player.play() } else { player.pause() }
    }

    func skip(by seconds: Double) {
        let target = player.currentTime() + CMTime(seconds: seconds, preferredTimescale: 600)
        player.seek(to: max(target, .zero))
    }

    // MARK: Now Playing and media keys

    /// Hooks up the keyboard's media keys, AirPods controls and Control Center.
    private func setUpRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.player.play() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.player.pause() }
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [10]
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(by: 10) }
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [10]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(by: -10) }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard let video = info?.video else { return }
        var nowPlaying: [String: Any] = [
            MPMediaItemPropertyTitle: video.title,
            MPMediaItemPropertyArtist: video.channelName,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
        ]
        if let duration = video.duration { nowPlaying[MPMediaItemPropertyPlaybackDuration] = duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlaying
        updateNowPlayingTime()
    }

    private func updateNowPlayingTime() {
        let center = MPNowPlayingInfoCenter.default()
        guard var nowPlaying = center.nowPlayingInfo else { return }
        nowPlaying[MPNowPlayingInfoPropertyElapsedPlaybackTime] = player.currentTime().seconds
        nowPlaying[MPNowPlayingInfoPropertyPlaybackRate] = player.rate
        center.nowPlayingInfo = nowPlaying
        center.playbackState = player.rate == 0 ? .paused : .playing
    }
}
