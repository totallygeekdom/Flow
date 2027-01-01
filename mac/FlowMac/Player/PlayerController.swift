import AppKit
import AVFoundation
import AVKit
import MediaPlayer
import OSLog
import FlowCore

/// Why the picture is the quality it is, for reading in Console after the fact.
private let qualityLog = Logger(subsystem: "io.github.aedev.flow.mac", category: "quality")
/// How long a video takes to show its first picture, and where the time goes.
private let startLog = Logger(subsystem: "io.github.aedev.flow.mac", category: "start")

/// The files of a downloaded video.
struct DownloadedCopy {
    var file: URL
    var subtitle: URL?
}

/// A player action its button's symbol answers to.
enum PlayerNudge: Hashable {
    case back, forward, stepBack, stepForward, previous, next
}

/// Owns the one `AVPlayer` the app uses and everything about what's playing.
///
/// `@MainActor` means all of this runs on the main thread, which SwiftUI and
/// AVKit both expect. Network calls still happen in the background because
/// `await SharedEngine...` hops off the main thread while it waits.
@MainActor
@Observable
final class PlayerController {
    let player = AVPlayer()
    /// "Play on": told of every seek, so other devices learn the new position.
    @ObservationIgnored var onSeek: (() -> Void)?
    /// "Play on": takes "Play next" (true) or "Add to queue" while another device is driven from here.
    @ObservationIgnored var playElsewhere: ((Video, Bool) -> Bool)?

    private(set) var info: PlayerInfo?
    /// The video last asked for, which `info` only catches up with once its streams have arrived.
    private(set) var requestedID: String?
    /// Counts requests to play or stop, so a slow, older one can't take over from a newer one.
    @ObservationIgnored private var request = 0
    /// Where the next video you open should start, for a time written in a note.
    @ObservationIgnored private var startAt: (videoId: String, seconds: Double)?
    private(set) var isLoading = false
    /// False from the moment a video is chosen until it has really started drawing frames, so the
    /// Shorts page can cover the player with the poster instead of showing the last video's frame.
    private(set) var hasShownFrames = false
    private(set) var errorMessage: String?
    /// What to try, under [errorMessage].
    private(set) var errorHint: String?
    private(set) var errorOffersSessionReset = false
    private(set) var isPlaying = false
    /// Playback position, updated four times a second while playing.
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    /// True once a video has played to its end, until it's replayed or you seek back.
    private(set) var hasEnded = false {
        didSet {
            guard hasEnded != oldValue else { return }
            if hasEnded { makeEndPicture() } else { endPicture = nil }
        }
    }
    /// See `EndPicture`.
    var endPicture: CGImage?
    /// When the frame-step buttons can be used: only on a paused video with a known length, like
    /// Android. A live stream has nothing to step through.
    var canStepFrames: Bool {
        info != nil && !isPlaying && !isLoading && !hasEnded && duration > 0 && info?.isLive != true
    }
    var isLooping = UserDefaults.standard.bool(forKey: "loopVideos") {
        didSet { UserDefaults.standard.set(isLooping, forKey: "loopVideos") }
    }
    var volume: Float = 1 { didSet { applyVolume(); volumeChanged() } }
    /// YouTube's loudness data for what's playing, in dB (0 or less).
    @ObservationIgnored var loudnessGainDb = 0.0

    /// Your volume, turned down for loud videos when "Normalize volume" is on (Android's default).
    func applyVolume() {
        let normalize = UserDefaults.standard.object(forKey: "videoVolumeNormalization") as? Bool ?? true
        player.volume = volume * (normalize ? Float(pow(10, loudnessGainDb / 20)) : 1)
    }
    var rate: Float = 1 { didSet { if isPlaying { player.rate = rate } } }
    /// Maximum video height, e.g. 1080; 0 is Android's "Auto". A pick in the player goes through
    /// `chooseQuality`, which also applies it to what's playing.
    var maxHeight: Int = PlayerController.preferredMaxHeight {
        didSet {
            // Android's "Remember quality", off by default: a pick in the player is for this video.
            if UserDefaults.standard.bool(forKey: "rememberVideoQuality") {
                UserDefaults.standard.set(Self.stored(maxHeight), forKey: "preferredQuality")
            }
            applyQualityCap(to: player.currentItem)
        }
    }

    /// The Settings window's quality, which every video starts at.
    var defaultMaxHeight: Int = PlayerController.preferredMaxHeight {
        didSet {
            UserDefaults.standard.set(Self.stored(defaultMaxHeight), forKey: "preferredQuality")
            chooseQuality(defaultMaxHeight)
        }
    }

    /// Shorts always loop, whatever the Loop setting says.
    var loopsCurrentVideo = false
    /// Goes up each time a Short reaches its end, for the Shorts playback modes.
    private(set) var shortLoopCount = 0
    /// Shorts have their own speed and quality (Android's defaults: 1x and 720p).
    var shortsRate = Float(UserDefaults.standard.object(forKey: "shortsPlaybackSpeed") as? Double ?? 1) {
        didSet {
            UserDefaults.standard.set(Double(shortsRate), forKey: "shortsPlaybackSpeed")
            if isPlaying, loopsCurrentVideo { player.rate = shortsRate }
        }
    }
    var shortsMaxHeight = UserDefaults.standard.object(forKey: "shortsMaxHeight") as? Int ?? 720 {
        didSet {
            UserDefaults.standard.set(shortsMaxHeight, forKey: "shortsMaxHeight")
            applyQualityCap(to: player.currentItem)
            if loopsCurrentVideo { Task { await qualityChanged() } }
        }
    }
    /// The speed to play at, and the height to cap at, for whatever is on screen.
    private var playRate: Float { loopsCurrentVideo ? shortsRate : rate }
    private var heightCap: Int {
        let picked = loopsCurrentVideo ? shortsMaxHeight : maxHeight
        return picked == 0 ? .max : picked
    }

    /// The audio language picked for this video; nil is the original.
    private(set) var audioTrackID: String?

    /// Carries on from the same place in another of the video's languages.
    func selectAudioTrack(_ track: AudioTrackChoice) async {
        await reloadSound(track: track.id, name: track.name)
    }

    /// Whether the language playing comes with YouTube's "Stable volume" copy.
    var hasStableVolume: Bool {
        guard let info, info.hlsManifestURL == nil else { return false }
        return info.adaptiveFormats.contains { format in
            format.isAudio && format.isStableVolume
                && (audioTrackID == nil ? format.isDefaultAudioTrack : format.audioTrackID == audioTrackID)
        }
    }

    /// Takes up the "Stable volume" setting for what's playing now.
    func stableVolumeChanged() async {
        guard hasStableVolume else { return }
        await reloadSound(track: audioTrackID, name: "stable volume")
    }

    /// Takes up "Video audio quality" for what's playing now.
    func audioQualityChanged() async {
        guard info?.isLive == false else { return }
        await reloadSound(track: audioTrackID, name: "audio quality")
    }

    private func reloadSound(track: String?, name: String) async {
        guard let info, let source = info.bestSource(maxHeight: heightCap, audioTrack: track, stableVolume: Self.stableVolume, preferFiles: AudioEffects.shared.needsTap, audioQuality: Self.soundQuality(short: info.video.isShort)) else { return }
        let ticket = request
        let cap = heightCap
        do {
            let (item, used) = try await Self.makeItem(for: source, fallback: info, quality: cap)
            guard ticket == request else { return }
            if case .hls = used {
                await Self.preferAudio(UserDefaults.standard.string(forKey: "preferredAudioLanguage") ?? "original", on: item)
                guard ticket == request else { return }
            }
            applyQualityCap(to: item)
            let resume = player.currentTime()
            let wasPlaying = player.timeControlStatus != .paused
            await AudioEffects.shared.apply(to: item)
            guard ticket == request else { return }
            player.replaceCurrentItem(with: item)
            // A live stream carries on at its live edge.
            if !info.isLive {
                await player.seek(to: resume, toleranceBefore: .zero, toleranceAfter: .zero)
                guard ticket == request else { return }
            }
            streamQuality = cap
            audioTrackID = track
            useLoudness(of: used, in: info)
            streamURL = Self.url(of: used)
            if wasPlaying { player.rate = playRate }
        } catch {
            print("Audio track: couldn't switch to \(name): \(error)")
        }
    }

    @ObservationIgnored private var silenceObserver: Any?
    @ObservationIgnored private var isSkippingSilence = false

    /// Runs through a silent stretch at speed, and goes back to yours when the sound returns.
    private func skipSilenceTick(_ seconds: Double) {
        guard isSkippingSilence || AudioEffects.skipsSilence, player.rate != 0 else {
            isSkippingSilence = false
            return
        }
        let silent = AudioEffects.skipsSilence && AudioEffects.shared.isSilent(at: seconds, in: player.currentItem)
        guard silent != isSkippingSilence else { return }
        isSkippingSilence = silent
        player.rate = silent ? min(playRate * 3, 8) : playRate
    }

    /// Takes up the "Skip silence" setting for what's playing now.
    func skipSilenceChanged() async {
        await AudioEffects.shared.apply(to: player.currentItem)
        await takeUpSoundEffects()
    }

    @ObservationIgnored private var isSwitchingToFiles = false

    /// The equalizer and "Skip silence" can't reach a stream, so when one is turned on while a
    /// stream is playing, carry on from the same place with the picture and sound files.
    func takeUpSoundEffects() async {
        guard AudioEffects.shared.needsTap, !isSwitchingToFiles, let info, !info.isLive,
              info.video.id == requestedID, let stream = info.hlsManifestURL, streamURL == stream else { return }
        isSwitchingToFiles = true
        defer { isSwitchingToFiles = false }
        await reloadSound(track: audioTrackID, name: "sound effects")
    }

    /// Holding on the video (or a Short) speeds it up until you let go.
    func setSpeedBoost(_ on: Bool, speed: Float = 2) {
        guard info != nil, player.currentItem != nil, isPlaying else { return }
        player.rate = on ? speed : playRate
    }

    /// Play the first Up next video when one ends, like Flow on Android.
    var autoplay = UserDefaults.standard.object(forKey: "autoplay") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoplay, forKey: "autoplay") }
    }
    /// Up next for the current video, and the token that loads its comments.
    private(set) var related: [Video] = []
    /// Where the next page of related videos loads from; nil at the end.
    private(set) var relatedContinuation: String?
    private(set) var relatedLoadFailed = false
    /// Playlists, Mixes and Shorts shelves listed among the related videos.
    private(set) var relatedShelves: [RelatedShelf] = []
    /// The "#tags" above the current video's title.
    private(set) var hashtags: [String] = []
    private(set) var descriptionExtras = DescriptionExtras()
    /// Where the Timed comments point, in seconds, for dots on the seek bar.
    var commentMarks: [Int] = []
    /// What "Save Frame" has to say, shown once.
    var frameMessage: String?
    @ObservationIgnored private var isLoadingRelated = false
    /// Android's sound-only playback: the picture isn't loaded while `ListeningWindow` is up.
    private(set) var isSoundOnly = false
    private(set) var commentsToken: String?
    private(set) var commentsTurnedOff = false
    /// Filled when the video is a collaboration: two or more channels.
    private(set) var collaborators: [Collaborator] = []
    /// YouTube's own like count for the current video, when the watch page has one.
    private(set) var likeCount: Int?
    private(set) var subscriberText: String?
    private(set) var liveChatToken: String?
    private(set) var chatReplayToken: String?
    /// Subtitles: the tracks on offer, the one showing (nil = off), and its lines.
    private(set) var captionTracks: [CaptionTrack] = []
    private(set) var selectedCaption: CaptionTrack?
    /// Counts of the actions whose button symbols move (`symbolSwap`).
    var nudges: [PlayerNudge: Int] = [:]
    /// When Previous or Next was last used, for a button that appears just afterwards.
    @ObservationIgnored var nudgedAt: [PlayerNudge: Date] = [:]
    private var captionCues: [CaptionCue] = []
    /// The lines to show right now, if subtitles are on.
    var currentCaption: String? { selectedCaption == nil ? nil : CaptionParser.text(in: captionCues, at: currentTime) }
    /// Speed memory, sleep timer, autoplay delay and friends (see `PlayerController+Playback`).
    @ObservationIgnored var speedBeforeOverride: Float?
    var sleepTimer: SleepTimerState?
    @ObservationIgnored var sleepTask: Task<Void, Never>?
    var countdown: AutoplayCountdown?
    @ObservationIgnored var countdownTask: Task<Void, Never>?
    @ObservationIgnored var pausedAt: Date?
    @ObservationIgnored var pausedForMute = false
    /// Where a preview on Home had got to when you opened its video, so it carries on from there.
    @ObservationIgnored var previewHandoff: (id: String, seconds: Double)?
    /// Goes up when a video should open full screen.
    private(set) var fullscreenRequests = 0

    /// SponsorBlock (see `PlayerController+SponsorBlock`).
    @ObservationIgnored let sponsorBlock = SponsorBlockEngine()
    var sponsorSegments: [SponsorSegment] = []
    /// Where the video was when the engine was last asked about segments.
    @ObservationIgnored var sponsorAskedAt = 0.0
    var skipButtonSegment: SponsorSegment?
    var isSponsorBlockOffForVideo = false
    /// The seek bar is being dragged, so nothing is skipped until it's let go.
    var isScrubbing = false {
        didSet {
            if isScrubbing, !oldValue { scrubTarget = nil }
            // Where the bar was put, not `currentTime`, which the player may have moved since.
            if oldValue, !isScrubbing, let scrubTarget { seek(to: scrubTarget) }
        }
    }
    @ObservationIgnored private var scrubTarget: Double?
    /// A seek hasn't landed, so the player still says where it was.
    @ObservationIgnored private var isSeeking = false
    @ObservationIgnored private var latestSeek = 0
    /// The video's chapters, in order.
    private(set) var chapters: [Chapter] = []
    var currentChapter: Chapter? { Chapter.current(in: chapters, at: currentTime) }
    /// The "most replayed" curve for the seek bar.
    private(set) var heatmap: Heatmap?
    /// How far the video has loaded, in seconds.
    private(set) var bufferedTime: Double = 0
    /// The quality of the picture on screen (its short side, as on Android); 0 until there is one.
    /// `maxHeight` is only the most you allow.
    private(set) var playingHeight = 0
    /// Playback is waiting for more of the video.
    private(set) var isBuffering = false
    /// Android's "Stats for nerds" box over the video.
    var showsStats = false
    /// Set when a video ends and autoplay picked the next one. `ContentView`
    /// opens it (or the mini player just plays it) and clears this.
    var autoplayRequest: Video?

    /// What plays next (see `PlayerController+Queue`).
    private(set) var queue = PlaybackQueue()
    /// The video that was up when Shorts took the player, with its queue and place. Android
    /// pauses it and hides its mini player while you're in Shorts, and it's there afterwards.
    @ObservationIgnored private var setAside: (video: Video, queue: PlaybackQueue, seconds: Double)?
    @ObservationIgnored private var holdsShort = false
    /// A video coming back after Shorts, which loads paused.
    @ObservationIgnored private var loadsPaused: String?
    /// The tab whose video or Shorts page has the player (`AppState.tabID`); nil once playback is
    /// closed. A page in any other tab leaves the player alone until asked.
    private(set) var pageOwner: UUID?

    /// A page in `tab` is about to play.
    func claim(for tab: UUID) {
        guard pageOwner != tab else { return }
        // Another tab's Shorts no longer loop or take the media keys.
        loopsCurrentVideo = false
        stepShort = nil
        pageOwner = tab
    }

    /// The video that was last asked for, loaded or not, until playback is closed.
    @ObservationIgnored private(set) var nowPlaying: Video?
    /// Set by the queue and autoplay, so loading that video doesn't count as leaving the queue.
    @ObservationIgnored var advancingTo: String?
    var notice: PlayerNotice?

    /// The video autoplay would pick: the first Up next you haven't mostly watched.
    var upNext: Video? {
        let shown = library.visible(related)
        return shown.first { !$0.isShort && library.watchedFraction($0.id) < 0.9 } ?? shown.first
    }

    static let qualityOptions = [2160, 1440, 1080, 720, 480, 360]

    /// The video pages' own pictures, for the shrink into the mini player.
    /// Every picture of the player but the moving one, to take the frame on screen from.
    @ObservationIgnored let surfaces = NSHashTable<PlayerLayerView>.weakObjects()
    @ObservationIgnored let pageSurfaces = NSHashTable<PlayerLayerView>.weakObjects()
    /// Set by `PlayerSurface` once the video layer exists.
    @ObservationIgnored var pictureInPicture: AVPictureInPictureController? {
        didSet {
            pipReturn.player = self
            pictureInPicture?.delegate = pipReturn
            pipObserver = pictureInPicture?.observe(\.isPictureInPictureActive, options: [.initial, .new]) { [weak self] pip, _ in
                let active = pip.isPictureInPictureActive
                Task { @MainActor in
                    guard let self else { return }
                    self.isPictureInPictureActive = active
                    self.applyQualityCap(to: self.player.currentItem)
                }
            }
        }
    }
    /// True while the video is in the floating Picture in Picture window.
    private(set) var isPictureInPictureActive = false
    @ObservationIgnored private var pipObserver: NSKeyValueObservation?
    /// Picture in Picture was opened by leaving the app, so coming back closes it.
    @ObservationIgnored private var startedAutoPictureInPicture = false
    @ObservationIgnored private let pipReturn = PictureInPictureReturn()
    /// Shows a video's page, for coming back from the floating window after leaving it.
    @ObservationIgnored var openVideoPage: ((Video) -> Void)?

    /// The floating window's button: Flow comes to the front, on the video.
    func returnFromPictureInPicture() {
        // The window coming into view must not also close the floating window, mid-way.
        startedAutoPictureInPicture = false
        NSApp.unhide(nil)
        let window = pageSurfaces.allObjects.compactMap(\.window).first ?? NSApp.windows.first {
            $0.canBecomeMain && ($0.isVisible || $0.isMiniaturized)
        }
        if let window {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            // The main window was closed: opening the running app again brings a new one.
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: .init())
        }
        NSApp.activate(ignoringOtherApps: true)
        // Shorts stop when you leave their page, so only a video can be floating without one.
        if !loopsCurrentVideo, !isOnVideoPage, let nowPlaying { openVideoPage?(nowPlaying) }
    }

    /// Android's "Auto Picture-in-Picture" (on by default): a video that's playing moves to the
    /// floating window when you leave the app, and back when you return. On a Mac "leaving" means
    /// the video's window can no longer be seen; beside another app it just stays where it is.
    func playerWindowChanged(visible: Bool) {
        if loopsCurrentVideo { return shortsWindowChanged(visible: visible) }
        guard let pictureInPicture else { return }
        if visible {
            guard startedAutoPictureInPicture else { return }
            startedAutoPictureInPicture = false
            pictureInPicture.stopPictureInPicture()
        } else if UserDefaults.standard.object(forKey: "autoPipEnabled") as? Bool ?? true,
                  isPlaying, isOnVideoPage, !isSoundOnly,
                  !pictureInPicture.isPictureInPictureActive, pictureInPicture.isPictureInPicturePossible {
            startedAutoPictureInPicture = true
            pictureInPicture.startPictureInPicture()
        }
    }

    /// A Short that leaving the app paused, to carry on when you're back.
    @ObservationIgnored private var pausedByLeaving = false

    /// Android's two Shorts settings, both off by default: a playing Short moves to the floating
    /// window when its own is out of sight, or else pauses unless background play is on.
    private func shortsWindowChanged(visible: Bool) {
        let defaults = UserDefaults.standard
        if visible {
            if startedAutoPictureInPicture {
                startedAutoPictureInPicture = false
                pictureInPicture?.stopPictureInPicture()
            }
            if pausedByLeaving {
                pausedByLeaving = false
                if !isPlaying { togglePlayPause() }
            }
        } else if isPlaying {
            if defaults.bool(forKey: "shortsPipEnabled"), let pictureInPicture,
               pictureInPicture.isPictureInPicturePossible {
                startedAutoPictureInPicture = true
                pictureInPicture.startPictureInPicture()
            } else if !defaults.bool(forKey: "shortsBackgroundPlay") {
                pausedByLeaving = true
                togglePlayPause()
            }
        }
    }

    private let library: LibraryModel
    /// The saved file of a video, when you've downloaded it. Set by the app.
    @ObservationIgnored var downloadedCopy: (String) -> DownloadedCopy? = { _ in nil }
    /// A video you chose to open, for "Download videos you open". Set by the app.
    @ObservationIgnored var openedVideo: (Video) -> Void = { _ in }
    /// The furthest point reached in the current video, for watch history.
    private var furthestTime: Double = 0
    /// Where the last frame step is still seeking to.
    @ObservationIgnored private var stepGoal: Double?
    /// The frame rate of a downloaded file, which has no format list to say.
    @ObservationIgnored private var fileFrameRate: Float?

    private var timeObserver: Any?
    private var rateObserver: NSKeyValueObservation?
    private var bufferingObserver: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?
    private var troubleObservers: [NSObjectProtocol] = []
    /// The stream being played, and how often this video has had to be asked for again.
    @ObservationIgnored private var streamURL: URL?
    /// The quality the playing stream was made for.
    @ObservationIgnored private var streamQuality = 0
    @ObservationIgnored private var recoveries = 0
    @ObservationIgnored private var isRecovering = false

    init(library: LibraryModel) {
        self.library = library
        setUpRemoteCommands()
        AudioEffects.shared.needsTapAgain = { [weak self] in
            Task { await self?.takeUpSoundEffects() }
        }
        // "Skip silence" needs a finer clock than the one below.
        silenceObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.05, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated { self?.skipSilenceTick(time.seconds) }
        }
        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Letting go of the seek bar must not find the old time written back over it.
                let isSettled = !self.isScrubbing && !self.isSeeking
                if isSettled {
                    self.currentTime = time.seconds.isFinite ? time.seconds : 0
                    self.furthestTime = max(self.furthestTime, self.currentTime)
                }
                // A new item (the queue moving on) arrives with its picture on.
                if self.isSoundOnly { self.applyPicture() }
                if isSettled { self.sponsorBlockTick() }
                self.reportToRecap()
                if !self.hasShownFrames, self.player.rate != 0, self.currentTime > 0.05 {
                    self.hasShownFrames = true
                    self.logStart("first picture")
                }
                // Only on a change: every write redraws whatever reads it.
                if let itemDuration = self.player.currentItem?.duration.seconds, itemDuration.isFinite,
                   itemDuration != self.duration {
                    self.duration = itemDuration
                }
                let loaded = self.player.currentItem?.loadedTimeRanges.map(\.timeRangeValue)
                    .first { $0.containsTime(time) }.map { $0.end.seconds } ?? 0
                if loaded != self.bufferedTime { self.bufferedTime = loaded }
                let size = self.player.currentItem?.presentationSize ?? .zero
                let playing = Int(min(size.width, size.height))
                if playing > 0, playing != self.playingHeight {
                    let asked = self.heightCap == .max ? "Auto" : "\(self.heightCap)p"
                    qualityLog.notice("Picture is now \(playing)p (asked \(asked, privacy: .public))")
                    self.playingHeight = playing
                }
                // Now Playing only needs whole seconds.
                if Int(self.currentTime * 4) % 4 == 0 { self.updateNowPlayingTime() }
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main
        ) { [weak self] note in
            MainActor.assumeIsolated {
                guard let self, let item = note.object as? AVPlayerItem,
                      item === self.player.currentItem else { return }
                // "Play once": a Short stops at its end, with a button to play it again.
                let stops = self.loopsCurrentVideo && !self.isLooping
                    && UserDefaults.standard.string(forKey: "shortsPlaybackMode") == ShortsPlaybackMode.once.rawValue
                self.hasEnded = stops || !(self.isLooping || self.loopsCurrentVideo)
                if stops { return }
                if !self.loopsCurrentVideo, !self.isLooping, self.sleepTimer != nil, self.sleepTimer?.fireAt == nil {
                    self.fireSleepTimer()
                } else if self.isLooping || self.loopsCurrentVideo {
                    self.player.seek(to: .zero)
                    self.player.rate = self.playRate
                    if self.loopsCurrentVideo { self.shortLoopCount += 1 }
                } else {
                    self.advanceAfterEnd()
                }
            }
        }
        // A link YouTube stops serving part way shows up as a stall or a failed item.
        troubleObservers = [AVPlayerItem.playbackStalledNotification, AVPlayerItem.failedToPlayToEndTimeNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated {
                    guard let self, let item = note.object as? AVPlayerItem, item === self.player.currentItem else { return }
                    Task { await self.recoverIfRefused() }
                }
            }
        }
        bufferingObserver = player.observe(\.timeControlStatus) { [weak self] player, _ in
            let waiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            Task { @MainActor in self?.isBuffering = waiting }
        }
        rateObserver = player.observe(\.rate) { [weak self] player, _ in
            let playing = player.rate != 0
            Task { @MainActor in
                self?.isPlaying = playing
                if playing { self?.stepGoal = nil }
                if playing { self?.hasEnded = false }
                self?.playbackChanged(playing: playing)
                self?.updateNowPlayingTime()
            }
        }
    }

    // MARK: Loading

    /// Fetches stream URLs for `video` and starts playing it.
    func play(_ video: Video) async { await play(video, isShort: false) }

    /// A Short, played by its own player: whatever video was up waits for you to leave.
    func playShort(_ video: Video) async { await play(video, isShort: true) }

    /// Stops the Short and brings back what Shorts took over from, paused where it was.
    func leaveShorts() {
        let waiting = setAside
        stop()
        guard let waiting else { return }
        queue = waiting.queue
        advancingTo = waiting.video.id
        loadsPaused = waiting.video.id
        if waiting.seconds > 0 { startAt = (waiting.video.id, waiting.seconds) }
        Task { await play(waiting.video) }
    }

    private func play(_ video: Video, isShort: Bool) async {
        if isShort {
            if !holdsShort, let current = nowPlaying, current.id != video.id {
                let loaded = info?.video.id == current.id
                let asked = startAt?.videoId == current.id ? startAt?.seconds : nil
                // A live stream comes back at its newest part.
                let seconds = loaded && info?.isLive != true ? currentTime : asked ?? 0
                setAside = (current, queue, seconds)
                queue = PlaybackQueue()
            }
            holdsShort = true
        } else if video.id != nowPlaying?.id {
            // Some other video takes over for good.
            holdsShort = false
            setAside = nil
        }
        let startsPaused = loadsPaused == video.id
        loadsPaused = nil
        let advancing = advancingTo
        advancingTo = nil
        if info?.video.id == video.id, player.currentItem != nil {
            // Back on the video that's loaded: drop any request for another one still in flight.
            if requestedID != video.id {
                request += 1
                requestedID = video.id
                isLoading = false
            }
            return
        }
        // Opening some other video leaves the queue, as on Android.
        if queue.currentId != video.id, advancing != video.id { queue.clear() }
        nowPlaying = video
        queue.recordOpened(video)

        request += 1
        let ticket = request
        requestedID = video.id
        recoveries = 0
        cancelCountdown()
        // Autoplay and the queue moving on don't count as you opening a video.
        let openedByYou = advancing != video.id && !loopsCurrentVideo && !isSoundOnly
        if openedByYou, UserDefaults.standard.bool(forKey: "openVideosFullscreen") { fullscreenRequests += 1 }
        finishCurrentVideo()
        applySponsorBlockSettings()
        // A file on this Mac: nothing online is asked about it.
        let isLocal = LocalMedia.isLocal(video.id)
        if !isLocal { sponsorBlock.load(video.id) }
        player.isMuted = false
        refreshSponsorState()
        related = []
        relatedContinuation = nil
        relatedShelves = []
        hashtags = []
        descriptionExtras = DescriptionExtras()
        commentMarks = []
        relatedLoadFailed = false
        commentsToken = nil
        commentsTurnedOff = false
        collaborators = []
        audioTrackID = nil
        // Without "Remember quality", the next video starts at the Settings quality again.
        if maxHeight != Self.preferredMaxHeight { maxHeight = Self.preferredMaxHeight }
        likeCount = nil
        subscriberText = nil
        liveChatToken = nil
        chatReplayToken = nil
        chapters = []
        heatmap = nil
        bufferedTime = 0
        playingHeight = 0
        loudnessGainDb = 0
        applyVolume()
        captionTracks = []
        selectedCaption = nil
        captionCues = []
        isLoading = true
        clearError()
        startAsked = (.now, isShort, prepared[video.id] != nil)
        hasShownFrames = false
        hasEnded = false
        player.pause()
        // Shorts swap videos in the same spot, so drop the old picture rather than flash its last frame.
        if loopsCurrentVideo { player.replaceCurrentItem(with: nil) }
        currentTime = 0
        duration = 0
        defer { if ticket == request { isLoading = false } }

        do {
            // A downloaded video plays from its file, as on Android, with or without a network.
            // A recovered file counts as local too, and is only known to the downloads.
            let copy = downloadedCopy(video.id)
            var info: PlayerInfo
            var source: PlaybackSource?
            let item: AVPlayerItem
            if let copy {
                info = Self.info(for: video, copy: copy)
                item = AVPlayerItem(url: copy.file)
            } else {
                info = try await isLocal
                    ? LocalMediaStore.shared.playerInfo(for: video)
                    : playerInfo(for: video.id)
                guard ticket == request else { return }
                logStart("streams known")
                let language = UserDefaults.standard.string(forKey: "preferredAudioLanguage") ?? "original"
                audioTrackID = info.preferredAudioTrack(language: language)
                guard let best = info.bestSource(maxHeight: heightCap, audioTrack: audioTrackID, stableVolume: Self.stableVolume, preferFiles: AudioEffects.shared.needsTap, audioQuality: Self.soundQuality(short: video.isShort)) else {
                    throw InnerTubeError.noPlayableStream
                }
                var chosen = best
                await Self.loadMaster(of: chosen, into: &info)
                guard ticket == request else { return }
                streamQuality = heightCap
                do {
                    (item, chosen) = try await Self.makeItem(for: chosen, fallback: info, quality: heightCap, settle: false)
                    logStart("item made")
                } catch {
                    // Picture and sound didn't join. Ask YouTube once more before settling for
                    // the single low-quality file.
                    guard ticket == request else { return }
                    if case .separate(let picture, _) = chosen,
                       await Self.isRefused(picture.url, at: 0, userAgent: info.userAgent) {
                        SharedEngine.reportRefused(picture.url, videoId: video.id)
                    }
                    info = try await SharedEngine.player(videoId: video.id)
                    guard ticket == request else { return }
                    audioTrackID = info.preferredAudioTrack(language: language)
                    guard let again = info.bestSource(maxHeight: heightCap, audioTrack: audioTrackID, stableVolume: Self.stableVolume, preferFiles: AudioEffects.shared.needsTap, audioQuality: Self.soundQuality(short: video.isShort)) else {
                        throw InnerTubeError.noPlayableStream
                    }
                    chosen = again
                    await Self.loadMaster(of: chosen, into: &info)
                    guard ticket == request else { return }
                    (item, chosen) = try await Self.makeItem(for: chosen, fallback: info, quality: heightCap)
                }
                source = chosen
                if case .hls = chosen { await Self.preferAudio(language, on: item) }
                useLoudness(of: chosen, in: info)
                guard ticket == request else { return }
                applyQualityCap(to: item)
            }
            // The list's copy may have details the player response lacks.
            info.video.thumbnailURL = info.video.thumbnailURL ?? video.thumbnailURL
            info.video.channelId = info.video.channelId ?? video.channelId
            info.video.channelThumbnailURL = info.video.channelThumbnailURL ?? video.channelThumbnailURL
            // The player response doesn't say what the list knew about these.
            info.video.isShort = info.video.isShort || video.isShort
            info.video.publishedAt = info.video.publishedAt ?? video.publishedAt
            info.video.publishedText = info.video.publishedText ?? video.publishedText
            self.info = info
            streamURL = source.flatMap { Self.url(of: $0) }
            library.markPlayable(video.id)
            // Android's list and its choice. A track you pick yourself lasts for this video.
            captionTracks = info.captionTracks
            if let track = startingCaption(info) {
                Task { await self.selectCaption(track) }
            }
            library.didStartWatching(info.video)
            if openedByYou && copy == nil && !info.isLive && !info.video.isShort { openedVideo(info.video) }
            currentTime = 0
            furthestTime = 0
            duration = info.video.duration ?? 0
            await AudioEffects.shared.apply(to: item)
            guard ticket == request else { return }
            player.replaceCurrentItem(with: item)
            stepGoal = nil
            fileFrameRate = nil
            if let copy {
                Task {
                    let tracks = try? await AVURLAsset(url: copy.file).loadTracks(withMediaType: .video)
                    let rate = try? await tracks?.first?.load(.nominalFrameRate)
                    if self.info?.video.id == video.id { self.fileFrameRate = rate }
                }
            }
            // Pick up where you left off, like Flow on Android. Shorts always start over,
            // and so does a video the queue moved to.
            // A time picked in a note wins over where you left off, then where Home's preview got to.
            let asked = startAt?.videoId == info.video.id ? startAt?.seconds : nil
            startAt = nil
            let handoff = previewHandoff?.id == info.video.id ? previewHandoff?.seconds : nil
            previewHandoff = nil
            if !loopsCurrentVideo, !queue.isReachedByAdvance(info.video.id) || asked != nil,
               let resume = asked ?? handoff ?? library.resumePosition(for: info.video) {
                await player.seek(to: CMTime(seconds: resume, preferredTimescale: 600))
                guard ticket == request else { return }
                currentTime = resume
                furthestTime = resume
            }
            if !loopsCurrentVideo { applyStartSpeed(channelId: info.video.channelId) }
            pausedAt = nil
            if !startsPaused, !(openedByYou && UserDefaults.standard.bool(forKey: "startVideosPaused")) { player.rate = playRate }
            logWaiting(ticket)
            if loopsCurrentVideo { startShortEarly(ticket) }
            updateNowPlayingInfo()
            if copy != nil { Task { await self.fillDetails(for: info.video.id) } }
            if !isLocal {
                if !loopsCurrentVideo { Task { await self.loadCollaborators(for: info.video.id) } }
                await loadWatchNext(for: info.video.id)
            }
        } catch {
            // A newer request replaced this one, or you left before it finished: nothing to report.
            guard ticket == request, !Task.isCancelled, !(error is CancellationError),
                  (error as? URLError)?.code != .cancelled else { return }
            show(error)
            // Remember videos that are really gone, so the feed can hide them. A bot wall or a
            // rate limit says nothing about the video.
            if (error as? PlayerRefusal)?.lasting == true {
                library.markUnplayable(video.id)
                // A removed video mustn't stop a playlist.
                if queue.hasNext, queue.currentIndex < queue.videos.count - 1 { Task { await playNextInQueue() } }
            }
        }
    }

    private static func info(for video: Video, copy: DownloadedCopy) -> PlayerInfo {
        var info = PlayerInfo(video: video, description: "", isLive: false, hlsManifestURL: nil,
                              muxedFormats: [], adaptiveFormats: [])
        if let subtitle = copy.subtitle {
            // "Title.en.srt" names its language.
            let code = subtitle.deletingPathExtension().pathExtension
            let name = Locale.current.localizedString(forLanguageCode: code) ?? code
            info.captionTracks = [CaptionTrack(languageCode: code, name: "\(name) (downloaded)", baseURL: subtitle)]
            // Android turns a subtitle file kept with the video on by itself.
            info.automaticCaption = subtitle
        }
        return info
    }

    /// The description and the like still come from YouTube when there's a network.
    private func fillDetails(for videoId: String) async {
        guard let online = try? await SharedEngine.player(videoId: videoId), info?.video.id == videoId else { return }
        info?.description = online.description
        info?.video.viewCount = online.video.viewCount
        info?.video.channelId = info?.video.channelId ?? online.video.channelId
    }

    /// The subtitles a video starts with. Shorts keep their own choice once you've made one:
    /// off, or the language last picked for one.
    private func startingCaption(_ info: PlayerInfo) -> CaptionTrack? {
        let choice = loopsCurrentVideo ? UserDefaults.standard.string(forKey: "shortsCaptions") ?? "" : ""
        switch choice {
        case "": return info.captionTracks.first { $0.baseURL == info.automaticCaption }
        case "off": return nil
        default: return info.captionTracks.first { $0.languageCode == choice }
        }
    }

    /// A pick from a Short's menu, kept for the next Shorts.
    func selectShortCaption(_ track: CaptionTrack?) async {
        UserDefaults.standard.set(track?.languageCode ?? "off", forKey: "shortsCaptions")
        await selectCaption(track)
    }

    /// Turns subtitles on with `track`, or off with nil.
    func selectCaption(_ track: CaptionTrack?) async {
        guard let track else {
            selectedCaption = nil
            captionCues = []
            return
        }
        let videoId = info?.video.id
        guard let cues = await SharedCaptions.cues(of: track, userAgent: info?.userAgent ?? "") else {
            print("Captions: couldn't load \(track.name)")
            return
        }
        guard info?.video.id == videoId else { return }
        captionCues = cues
        selectedCaption = track
    }

    /// Up next and the comments token. Kept here rather than on the video page
    /// so autoplay also works from the mini player.
    private func loadWatchNext(for videoId: String) async {
        guard let next = try? await SharedEngine.watchNext(videoId: videoId),
              info?.video.id == videoId else { return }
        related = withoutWatched(suggestable(next.related, to: videoId))
        relatedContinuation = next.relatedContinuation
        relatedShelves = next.shelves
        hashtags = next.hashtags
        descriptionExtras = next.extras
        commentsToken = next.commentsToken
        commentsTurnedOff = next.commentsTurnedOff
        chapters = next.chapters
        heatmap = next.heatmap
        likeCount = next.likeCount
        subscriberText = next.subscriberText
        liveChatToken = next.liveChatToken
        chatReplayToken = next.chatReplayToken
    }

    private func loadCollaborators(for videoId: String) async {
        let found = await SharedEngine.collaborators(videoId: videoId)
        guard info?.video.id == videoId, found.count > 1 else { return }
        collaborators = found
    }

    /// The next page of related videos, once the end of the list is reached.
    func loadMoreRelated() async {
        guard let token = relatedContinuation, !isLoadingRelated, let videoId = info?.video.id else { return }
        isLoadingRelated = true
        relatedLoadFailed = false
        defer { isLoadingRelated = false }
        do {
            let page = try await SharedEngine.moreRelated(token)
            // The video may have changed while YouTube answered.
            guard relatedContinuation == token, info?.video.id == videoId else { return }
            var shown = Set(related.map(\.id))
            let known = Set(relatedShelves.map(\.id))
            relatedShelves += page.shelves.filter { !known.contains($0.id) }
                .map { RelatedShelf(after: related.count + $0.after, content: $0.content) }
            // A later page drops watched videos outright: the list already has others.
            related += suggestable(page.videos, to: videoId)
                .filter { !isHiddenAsWatched($0) && shown.insert($0.id).inserted }
            relatedContinuation = page.continuation
        } catch {
            if relatedContinuation == token { relatedLoadFailed = true }
        }
    }

    /// Android's related rules: not this video, each once, and no Shorts when they're turned off.
    private func suggestable(_ videos: [Video], to videoId: String) -> [Video] {
        let shorts = UserDefaults.standard.object(forKey: "shortsContentEnabled") as? Bool ?? true
        var seen: Set<String> = [videoId]
        return videos.filter { (shorts || !$0.isShort) && seen.insert($0.id).inserted }
    }

    private func isHiddenAsWatched(_ video: Video) -> Bool {
        UserDefaults.standard.bool(forKey: "hideWatchedSuggestions")
            && library.visible([video], hideWatched: true).isEmpty
            && !library.data.isBlocked(video.channelId)
    }

    /// The first page keeps everything when all of it is watched, so autoplay can carry on.
    private func withoutWatched(_ videos: [Video]) -> [Video] {
        let unwatched = videos.filter { !isHiddenAsWatched($0) }
        return unwatched.isEmpty ? videos : unwatched
    }

    /// Whether the full video page is showing. When it isn't, the video keeps
    /// playing in the mini player, like Flow on Android.
    var isOnVideoPage: Bool { !visiblePages.isEmpty }
    /// The video and Shorts pages on screen. A set rather than one flag, because the next page
    /// can appear before the last one reports that it's gone.
    private var visiblePages: Set<UUID> = []

    func setPage(_ page: UUID, visible: Bool) {
        if visible { visiblePages.insert(page) } else { visiblePages.remove(page) }
        applyQualityCap(to: player.currentItem)
    }

    /// Back to the newest part of a live stream.
    func seekToLive() {
        guard let range = player.currentItem?.seekableTimeRanges.last?.timeRangeValue else { return }
        player.seek(to: range.end)
        player.rate = 1
    }

    func setSoundOnly(_ on: Bool) {
        isSoundOnly = on
        applyPicture()
    }

    private func applyPicture() {
        guard let item = player.currentItem else { return }
        for track in item.tracks where track.assetTrack?.mediaType == .video && track.isEnabled == isSoundOnly {
            track.isEnabled = !isSoundOnly
        }
        // HLS picks its own stream: ask for the smallest.
        if isSoundOnly { item.preferredPeakBitRate = 200_000 } else { item.preferredPeakBitRate = 0 }
    }

    /// Every tab without a video page of its own shows the mini player, including while the page
    /// is up in another tab. Shorts don't continue in it.
    func showsMiniPlayer(in tab: AppState) -> Bool {
        info != nil && !loopsCurrentVideo && tab.openedVideo == nil
            && pictureInPicture?.isPictureInPictureActive != true
    }

    /// Ends playback entirely (the mini player's close button).
    func stop() {
        isSoundOnly = false
        pausedByLeaving = false
        pageOwner = nil
        request += 1
        requestedID = nil
        isLoading = false
        clearError()
        hasEnded = false
        related = []
        relatedContinuation = nil
        relatedShelves = []
        hashtags = []
        descriptionExtras = DescriptionExtras()
        commentMarks = []
        relatedLoadFailed = false
        commentsToken = nil
        commentsTurnedOff = false
        collaborators = []
        audioTrackID = nil
        likeCount = nil
        subscriberText = nil
        liveChatToken = nil
        chatReplayToken = nil
        chapters = []
        heatmap = nil
        bufferedTime = 0
        playingHeight = 0
        captionTracks = []
        selectedCaption = nil
        captionCues = []
        pictureInPicture?.stopPictureInPicture()
        cancelCountdown()
        sponsorBlock.reset()
        player.isMuted = false
        sponsorSegments = []
        skipButtonSegment = nil
        queue.clear()
        queue.clearHistory()
        nowPlaying = nil
        setAside = nil
        holdsShort = false
        loadsPaused = nil
        finishCurrentVideo()
        currentTime = 0
        duration = 0
        player.pause()
        player.replaceCurrentItem(with: nil)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        MPNowPlayingInfoCenter.default().playbackState = .stopped
    }

    /// Reports how much of the current video was watched, so FlowNeuro can learn
    /// and the video can resume later. Called when switching videos and on quit.
    func finishCurrentVideo() {
        guard let info, info.video.id != "" else { return }
        let length = duration > 0 ? duration : (info.video.duration ?? 0)
        library.didFinishWatching(info.video, furthest: furthestTime, duration: length,
                                  position: currentTime, description: info.description)
        self.info = nil
        furthestTime = 0
        Recap.finish()
    }

    /// Watching time for the recap. Only the video that's actually loaded and playing counts.
    private func reportToRecap() {
        guard let info, info.video.id == requestedID, player.rate != 0,
              !LocalMedia.isLocal(info.video.id) else { return }
        Recap.progress(info.video, isLive: info.isLive, position: currentTime, duration: duration)
    }

    private func show(_ error: Error) {
        let refusal = error as? PlayerRefusal
        errorMessage = error.localizedDescription
        errorHint = refusal?.hint ?? "Try again later or check your network connection."
        errorOffersSessionReset = refusal?.offersSessionReset ?? false
    }

    private func clearError() {
        errorMessage = nil
        errorHint = nil
        errorOffersSessionReset = false
    }

    /// Loads the video that failed again, from the start of the request.
    func retry(resettingSession: Bool = false) async {
        guard let video = nowPlaying else { return }
        if resettingSession { SharedEngine.resetSession() }
        player.replaceCurrentItem(with: nil)
        // Not you opening it: don't go fullscreen or hold it paused again.
        advancingTo = video.id
        await play(video)
    }

    /// When the video being started was asked for, and whether its streams were asked for ahead.
    @ObservationIgnored private var startAsked: (at: ContinuousClock.Instant, isShort: Bool, ahead: Bool)?

    private func logStart(_ step: String) {
        guard let asked = startAsked else { return }
        let waited = ContinuousClock.now - asked.at
        startLog.notice("""
            \(asked.isShort ? "Short" : "video", privacy: .public), asked ahead \(asked.ahead): \
            \(step, privacy: .public) after \(waited.formatted(.units(allowed: [.milliseconds])), privacy: .public)
            """)
    }

    /// Some Shorts sit black until paused and played again: what the player says it's waiting for,
    /// each second that no picture has come.
    private func logWaiting(_ ticket: Int) {
        Task {
            for second in 1...20 {
                try? await Task.sleep(for: .seconds(1))
                guard ticket == request, !hasShownFrames, let item = player.currentItem else { return }
                let loaded = item.loadedTimeRanges.first?.timeRangeValue.duration.seconds ?? 0
                startLog.notice("""
                    no picture after \(second) s: rate \(self.player.rate), control \(self.player.timeControlStatus.rawValue), \
                    waiting \(self.player.reasonForWaitingToPlay?.rawValue ?? "no", privacy: .public), \
                    item \(item.status.rawValue), likely \(item.isPlaybackLikelyToKeepUp), full \(item.isPlaybackBufferFull), \
                    loaded \(loaded) s, error \(item.error?.localizedDescription ?? "none", privacy: .public)
                    """)
                if second == 2 { logStream(item, ticket) }
            }
        }
    }

    /// Android starts a Short once a quarter of a second of it has arrived
    /// (`SHORTS_BUFFER_FOR_PLAYBACK_MS`). AVPlayer would rather wait until it's sure of not
    /// stalling, which by the Mac's log went on with seconds of the Short already there. It still
    /// waits as usual if playback does catch up with the download.
    private func startShortEarly(_ ticket: Int) {
        Task {
            for _ in 0..<200 {
                guard ticket == request, !hasShownFrames, loopsCurrentVideo else { return }
                if player.timeControlStatus == .waitingToPlayAtSpecifiedRate,
                   let item = player.currentItem, item.status == .readyToPlay,
                   let loaded = item.loadedTimeRanges.first?.timeRangeValue, loaded.duration.seconds >= 0.25 {
                    logStart("started early")
                    return player.playImmediately(atRate: playRate)
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    /// An item that stays at "unknown" with nothing loaded says nothing itself. This says what
    /// kind it is, and whether YouTube's server answers for its address just then.
    private func logStream(_ item: AVPlayerItem, _ ticket: Int) {
        let url = streamURL
        let kind = item.asset is AVComposition ? "picture and sound joined" : (item.asset as? AVURLAsset)?.url.scheme ?? "other"
        let last = item.errorLog()?.events.last
        startLog.notice("""
            stuck item: \(kind, privacy: .public), tracks \(item.tracks.count), player \(self.player.status.rawValue), \
            current \(self.player.currentItem === item), \
            last logged error \(last?.errorStatusCode ?? 0) \(last?.errorComment ?? "none", privacy: .public)
            """)
        guard ticket == request, let url, url.scheme == "https", let userAgent = info?.userAgent else { return }
        Task {
            var probe = URLRequest(url: url, timeoutInterval: 10)
            probe.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            probe.setValue("bytes=0-1", forHTTPHeaderField: "Range")
            let asked = ContinuousClock.now
            let answer = try? await URLSession.shared.data(for: probe)
            let waited = (ContinuousClock.now - asked).formatted(.units(allowed: [.milliseconds]))
            startLog.notice("""
                stuck item's server answered \((answer?.1 as? HTTPURLResponse)?.statusCode ?? 0) after \(waited, privacy: .public)
                """)
        }
    }

    /// Stream addresses asked for ahead of time, for the Shorts next in line.
    @ObservationIgnored private var prepared: [String: (at: Date, info: Task<PlayerInfo, Error>)] = [:]

    /// Asks for a Short's streams before you get to it, as Android prepares the neighbouring ones.
    func prepare(_ videoId: String) {
        // YouTube's addresses go stale, so an old answer is asked for again.
        prepared = prepared.filter { $0.value.at.timeIntervalSinceNow > -600 }
        guard prepared[videoId] == nil, !LocalMedia.isLocal(videoId), downloadedCopy(videoId) == nil else { return }
        prepared[videoId] = (Date(), Task { try await SharedEngine.player(videoId: videoId) })
    }

    private func playerInfo(for videoId: String) async throws -> PlayerInfo {
        // Used once: whatever goes wrong next is asked about afresh.
        if let ahead = prepared.removeValue(forKey: videoId), ahead.at.timeIntervalSinceNow > -600,
           let info = try? await ahead.info.value {
            return info
        }
        return try await SharedEngine.player(videoId: videoId)
    }

    /// On Auto, HLS picks its own quality as bandwidth allows. A chosen quality needs no cap when
    /// its playlist has nothing else in it (see `makeItem`); otherwise it's the most allowed.
    private func applyQualityCap(to item: AVPlayerItem?) {
        // Android's "Lower quality when small", on by default: on Auto the mini player and Picture
        // in Picture don't need the full picture. A quality you chose stays as it is.
        let lower = UserDefaults.standard.object(forKey: "lowerQualityWhenSmall") as? Bool ?? true
        let small = !loopsCurrentVideo && (!isOnVideoPage || pictureInPicture?.isPictureInPictureActive == true)
        let pinned = (item?.asset as? AVURLAsset)?.url.scheme == PinnedPlaylist.scheme
        let cap: Int = heightCap != .max ? (pinned ? .max : heightCap) : lower && small ? 480 : .max
        item?.preferredMaximumResolution = cap == .max ? .zero : CGSize(width: Double(cap) * 16 / 9, height: Double(cap))
    }

    static var preferredMaxHeight: Int {
        let setting = UserDefaults.standard.string(forKey: "preferredQuality") ?? "1080p"
        // Settings stores "1080p" (strip the "p"), or "Auto".
        if setting == "Auto" { return 0 }
        return Int(setting.dropLast()) ?? 1080
    }

    private static func stored(_ height: Int) -> String { height == 0 ? "Auto" : "\(height)p" }

    /// A quality this video has: its height to cap at, and Android's name for it ("1080p60").
    struct QualityChoice: Identifiable {
        let height: Int
        let label: String
        var id: Int { height }
    }

    /// Only what this video offers in a form the Mac can play, best first.
    var qualityChoices: [QualityChoice] {
        guard let info, info.video.id == requestedID else { return [] }
        // Over HLS the playlist says, and it goes above 1080p where the Mac can decode that.
        let offered = info.hlsMaster.map(SharedEngine.hlsQualities) ?? []
        if !offered.isEmpty {
            return offered.map { entry in
                let side = Int(entry.quality), fps = Int(entry.frameRate)
                return QualityChoice(height: side, label: fps > 30 ? "\(side)p\(fps)" : "\(side)p")
            }
        }
        let videos = info.adaptiveFormats.filter { $0.isVideo && $0.isAVFoundationCompatible && $0.height != nil }
        return Dictionary(grouping: videos) { $0.qualityClass ?? 0 }
            .sorted { $0.key > $1.key }
            .map { side, formats in
                let fps = formats.compactMap(\.fps).max() ?? 0
                return QualityChoice(height: side, label: fps > 30 ? "\(side)p\(fps)" : "\(side)p")
            }
    }

    /// The row to tick: the best one within your limit, or 0 for Auto.
    var chosenQuality: Int {
        guard maxHeight != 0 else { return 0 }
        let choices = qualityChoices
        return (choices.first { $0.height <= maxHeight } ?? choices.last)?.height ?? 0
    }

    func chooseQuality(_ height: Int) {
        maxHeight = height
        Task { await qualityChanged() }
    }

    /// Loads the stream again for the new quality.
    private func qualityChanged() async {
        guard let info, info.video.id == requestedID,
              let source = info.bestSource(maxHeight: heightCap, audioTrack: audioTrackID, stableVolume: Self.stableVolume, preferFiles: AudioEffects.shared.needsTap, audioQuality: Self.soundQuality(short: info.video.isShort)),
              // One HLS address carries every quality, so there it's the pick that tells.
              Self.url(of: source) != streamURL || info.hlsManifestURL != nil && heightCap != streamQuality
        else { return }
        await reloadSound(track: audioTrackID, name: "quality")
    }

    /// If YouTube now refuses the link that's playing, asks again (the shared engine then tries a
    /// different client, as on Android) and carries on from the same place.
    private func recoverIfRefused() async {
        guard !isRecovering, recoveries < 3, let url = streamURL, let info else { return }
        isRecovering = true
        defer { isRecovering = false }
        let ticket = request
        guard await Self.isRefused(url, at: duration > 0 ? currentTime / duration : 0, userAgent: info.userAgent),
              ticket == request else { return }
        recoveries += 1
        SharedEngine.reportRefused(url, videoId: info.video.id)
        do {
            var fresh = try await SharedEngine.player(videoId: info.video.id)
            guard ticket == request, let source = fresh.bestSource(maxHeight: heightCap, audioTrack: audioTrackID, stableVolume: Self.stableVolume, preferFiles: AudioEffects.shared.needsTap, audioQuality: Self.soundQuality(short: fresh.video.isShort)) else { return }
            await Self.loadMaster(of: source, into: &fresh)
            guard ticket == request else { return }
            let cap = heightCap
            let (item, used) = try await Self.makeItem(for: source, fallback: fresh, quality: cap)
            guard ticket == request else { return }
            streamQuality = cap
            applyQualityCap(to: item)
            fresh.video = info.video
            self.info = fresh
            useLoudness(of: used, in: fresh)
            streamURL = Self.url(of: used)
            let resume = currentTime
            let wasPlaying = player.timeControlStatus != .paused || player.currentItem?.status == .failed
            await AudioEffects.shared.apply(to: item)
            guard ticket == request else { return }
            player.replaceCurrentItem(with: item)
            if !fresh.isLive {
                await player.seek(to: CMTime(seconds: resume, preferredTimescale: 600))
                guard ticket == request else { return }
            }
            if wasPlaying { player.rate = playRate }
        } catch {
            guard ticket == request else { return }
            show(error)
        }
    }

    /// Whether the server turns down a small request for the part of the file that was playing.
    /// A network that's merely slow or gone answers nothing, which isn't a refusal.
    private static func isRefused(_ url: URL, at fraction: Double, userAgent: String) async -> Bool {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let length = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "clen" }?.value.flatMap(Int.init)
        if let length, length > 1 {
            let start = min(Int(Double(length) * min(max(fraction, 0), 1)), length - 2)
            request.setValue("bytes=\(start)-\(start + 1)", forHTTPHeaderField: "Range")
        }
        guard let (_, response) = try? await URLSession.shared.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return false }
        return status == 403 || status == 410
    }

    private static func url(of source: PlaybackSource) -> URL {
        switch source {
        case .hls(let url): url
        case .muxed(let format): format.url
        case .separate(let video, _): video.url
        }
    }

    /// YouTube's stream servers expect the same user agent that asked for the URLs.
    private static func asset(for url: URL, userAgent: String) -> AVURLAsset {
        AVURLAsset(url: url, options: [
            "AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": userAgent],
        ])
    }

    /// An HLS stream carries its dubs inside: pick the preferred one there.
    private static func preferAudio(_ language: String, on item: AVPlayerItem) async {
        guard language != "original",
              let group = try? await item.asset.loadMediaSelectionGroup(for: .audible) else { return }
        let matches = AVMediaSelectionGroup.mediaSelectionOptions(
            from: group.options, filteredAndSortedAccordingToPreferredLanguages: [language])
        if let option = matches.first { item.select(option, in: group) }
    }

    private func useLoudness(of source: PlaybackSource, in info: PlayerInfo) {
        if case .separate(_, let audio) = source {
            loudnessGainDb = audio.loudnessGainDb
        } else {
            loudnessGainDb = info.loudnessGainDb
        }
        applyVolume()
    }

    /// Android's "Stable volume", off by default.
    static var stableVolume: Bool { UserDefaults.standard.bool(forKey: "videoStableVolume") }

    /// Android's "Video audio quality", High by default. Shorts keep their own. Auto is High, or
    /// Medium on a connection macOS calls expensive (Android: mobile data).
    static func soundQuality(short: Bool) -> PlayerInfo.AudioQuality {
        let stored = UserDefaults.standard.string(forKey: "videoAudioQuality")
        let chosen = stored.flatMap(PlayerInfo.AudioQuality.init(rawValue:)) ?? .high
        if short { return .high }
        guard chosen == .auto else { return chosen }
        return NetworkCost.shared.isExpensive ? .medium : .high
    }

    /// Fetches what an HLS stream really offers, for the quality menu and for holding a quality.
    private static func loadMaster(of source: PlaybackSource, into info: inout PlayerInfo) async {
        guard case .hls(let url) = source else { return }
        info.hlsMaster = await SharedEngine.hlsMaster(url, userAgent: info.userAgent)
    }

    /// `quality` is the chosen one, or `.max` for Auto. When picture and sound won't join,
    /// `settle` tries each quality below, then the one low-quality file, rather than failing.
    /// Returns what's being played, which after settling isn't what was asked for.
    private static func makeItem(for source: PlaybackSource, fallback info: PlayerInfo, quality: Int,
                                 settle: Bool = true) async throws -> (AVPlayerItem, PlaybackSource) {
        if !info.passedOver.isEmpty {
            qualityLog.notice("\(info.video.id, privacy: .public): passed over \(info.passedOver, privacy: .public)")
        }
        switch source {
        case .hls(let url):
            if quality != .max {
                // Android stays on the quality you chose and waits for it rather than stepping down.
                if let master = info.hlsMaster,
                   let pinned = SharedEngine.pinnedPlaylist(master, quality: quality, live: info.isLive) {
                    let asset = PinnedPlaylist.asset(pinned.playlist, userAgent: info.userAgent)
                    if (try? await asset.load(.isPlayable)) == true {
                        qualityLog.notice("\(info.video.id, privacy: .public): asked \(quality)p, playing only \(pinned.quality)p")
                        return (AVPlayerItem(asset: asset), source)
                    }
                }
                qualityLog.error("\(info.video.id, privacy: .public): couldn't hold \(quality)p, so the quality follows the network")
            }
            return (AVPlayerItem(asset: asset(for: url, userAgent: info.userAgent)), source)
        case .muxed(let format):
            return (AVPlayerItem(asset: asset(for: format.url, userAgent: info.userAgent)), source)
        case .separate(let wanted, let sound):
            var failure: Error = InnerTubeError.noPlayableStream
            for picture in [wanted] + (settle ? info.lowerPictures(than: wanted) : []) {
                do {
                    let joined = try await combine(video: picture.url, audio: sound.url, userAgent: info.userAgent)
                    qualityLog.notice("\(info.video.id, privacy: .public): joined \(picture.qualityClass ?? 0)p picture and sound")
                    return (AVPlayerItem(asset: joined), .separate(video: picture, audio: sound))
                } catch {
                    failure = error
                    logFailedJoin(of: picture, and: sound, in: info, error: error)
                    // Left early, or a newer video took over: nothing else is worth trying.
                    try Task.checkCancellation()
                }
            }
            // Files were chosen over the stream only for the equalizer: the stream beats one low file.
            if settle, let stream = info.hlsManifestURL {
                return try await makeItem(for: .hls(stream), fallback: info, quality: quality)
            }
            guard settle, let muxed = info.bestMuxed else { throw failure }
            qualityLog.error("\(info.video.id, privacy: .public): playing the single \(muxed.height ?? 0)p file")
            return (AVPlayerItem(asset: asset(for: muxed.url, userAgent: info.userAgent)), .muxed(muxed))
        }
    }

    private static func logFailedJoin(of picture: StreamFormat, and sound: StreamFormat, in info: PlayerInfo, error: Error) {
        let failure = error as NSError
        let underlying = failure.userInfo[NSUnderlyingErrorKey] as? NSError
        let client = URLComponents(url: picture.url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "c" }?.value ?? "?"
        qualityLog.error("\(info.video.id, privacy: .public): picture \(picture.itag) and sound \(sound.itag) from \(client, privacy: .public) didn't join: \(failure.domain, privacy: .public) \(failure.code), underlying \(underlying?.domain ?? "none", privacy: .public) \(underlying?.code ?? 0)")
    }

    /// YouTube sends HD video and audio as two separate files. An
    /// `AVMutableComposition` lays both tracks on one timeline so AVPlayer
    /// plays them as a single item.
    private static func combine(video videoURL: URL, audio audioURL: URL, userAgent: String) async throws -> AVComposition {
        let videoAsset = asset(for: videoURL, userAgent: userAgent)
        let audioAsset = asset(for: audioURL, userAgent: userAgent)
        async let videoTracks = videoAsset.loadTracks(withMediaType: .video)
        async let audioTracks = audioAsset.loadTracks(withMediaType: .audio)
        async let videoDuration = videoAsset.load(.duration)
        async let audioDuration = audioAsset.load(.duration)

        guard let videoTrack = try await videoTracks.first,
              let audioTrack = try await audioTracks.first else {
            throw InnerTubeError.noPlayableStream
        }
        // AVFoundation can read these files' picture as twice its real length, so stop at the sound's.
        let range = CMTimeRange(start: .zero, duration: min(try await videoDuration, try await audioDuration))

        let composition = AVMutableComposition()
        try composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)?
            .insertTimeRange(range, of: videoTrack, at: .zero)
        try composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)?
            .insertTimeRange(range, of: audioTrack, at: .zero)
        return composition
    }

    // MARK: Controls

    func pause() { player.pause() }

    func togglePlayPause() {
        // `info` is nil while the next video loads, when the player still holds the last one.
        guard info != nil, player.currentItem != nil else { return }
        if !hasShownFrames { logStart(player.rate == 0 ? "played by hand" : "paused by hand") }
        if hasEnded { seek(to: 0) }
        if player.rate == 0 { player.rate = playRate } else { player.pause() }
    }

    func togglePictureInPicture() {
        guard let pictureInPicture else { return }
        startedAutoPictureInPicture = false
        if pictureInPicture.isPictureInPictureActive {
            pictureInPicture.stopPictureInPicture()
        } else {
            pictureInPicture.startPictureInPicture()
        }
    }

    /// Moves `videoId` to `seconds`, now if it's loaded and when it loads if not.
    func start(_ videoId: String, at seconds: Double) {
        if info?.video.id == videoId, player.currentItem != nil {
            seek(to: seconds)
        } else {
            startAt = (videoId, seconds)
        }
    }

    func seek(to seconds: Double) {
        if isScrubbing { scrubTarget = seconds }
        jump(to: isScrubbing ? seconds : sponsorBlockTarget(for: seconds))
    }

    /// A seek that SponsorBlock doesn't adjust.
    func jump(to seconds: Double) {
        stepGoal = nil
        hasEnded = false
        pausedAt = nil
        cancelCountdown()
        currentTime = seconds
        latestSeek += 1
        let seek = latestSeek
        isSeeking = true
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            // A seek that a newer one cut short finishes too, and leaves the newer one's flag alone.
            Task { @MainActor [weak self] in
                if self?.latestSeek == seek { self?.isSeeking = false }
            }
        }
        onSeek?()
    }

    /// Settings > Player & playback > Seek Duration (Android's default: 10).
    static var skipSeconds: Int {
        let stored = UserDefaults.standard.integer(forKey: "skipSeconds")
        return stored > 0 ? stored : 10
    }

    func skipForward() {
        nudges[.forward, default: 0] += 1
        skip(by: Double(Self.skipSeconds))
    }
    func skipBack() {
        nudges[.back, default: 0] += 1
        skip(by: -Double(Self.skipSeconds))
    }

    /// Moves a paused video by one frame, for the frame-step buttons.
    /// Android seeks exactly to one frame away. (`AVPlayerItem.step` does nothing on streams.)
    func stepFrame(forward: Bool) {
        guard canStepFrames else { return }
        nudges[forward ? .stepForward : .stepBack, default: 0] += 1
        // Clicks that arrive before the last seek lands carry on from where it was heading.
        let position = stepGoal ?? player.currentTime().seconds
        guard position.isFinite,
              let target = FrameStep.target(from: position, duration: duration,
                                            frameRate: frameRate, forward: forward) else { return }
        stepGoal = target
        hasEnded = false
        pausedAt = nil
        cancelCountdown()
        currentTime = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 90_000), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            Task { @MainActor in
                if finished, self?.stepGoal == target { self?.stepGoal = nil }
            }
        }
    }

    /// The frame rate of the picture on screen; 30 when nothing says.
    private var frameRate: Float {
        guard let item = player.currentItem else { return 30 }
        let height = Int(item.presentationSize.height)
        let videos = (info?.adaptiveFormats ?? []).filter { $0.fps != nil }
        let shown = videos.first { $0.height == height } ?? videos.max { ($0.height ?? 0) < ($1.height ?? 0) }
        return shown?.fps.map { Float($0) } ?? fileFrameRate ?? 30
    }

    func skip(by seconds: Double) {
        stepGoal = nil
        hasEnded = false
        pausedAt = nil
        cancelCountdown()
        let now = player.currentTime().seconds
        let wanted = max((now.isFinite ? now : currentTime) + seconds, 0)
        let landing = sponsorBlockTarget(for: wanted)
        // A skipped segment's end has to be hit exactly, or the video would land back inside it.
        if landing == wanted {
            player.seek(to: CMTime(seconds: wanted, preferredTimescale: 600))
        } else {
            jump(to: landing)
        }
    }

    /// Set while the Shorts player is up, for the next and previous media keys.
    @ObservationIgnored var stepShort: ((Int) -> Void)?

    // MARK: Now Playing and media keys

    /// Hooks up the keyboard's media keys, AirPods controls and Control Center.
    private func setUpRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in if let step = self?.stepShort { step(1) } else { self?.playNextVideo() } }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in if let step = self?.stepShort { step(-1) } else { self?.playPreviousVideo() } }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        center.playCommand.addTarget { [weak self] _ in
            // Like the play button: at the chosen speed, and from the start once it has ended.
            Task { @MainActor in if self?.player.rate == 0 { self?.togglePlayPause() } }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.player.pause() }
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: Self.skipSeconds)]
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skipForward() }
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: Self.skipSeconds)]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skipBack() }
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
