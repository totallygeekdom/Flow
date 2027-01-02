import FlowCore
import AVFoundation
import FlowShared
import MediaToolbox
import Observation

/// The equalizer and "Skip silence", run on the sound as it plays through an audio tap.
/// A stream (HLS) carries no track to tap, so the player loads the picture and sound files
/// instead while either is wanted. Live videos only come as streams, so neither reaches them.
@Observable
@MainActor
final class AudioEffects {
    static let shared = AudioEffects()

    private static let equalizerKey = "eqStateJson"
    static let skipSilenceKey = "skipSilenceEnabled"

    private(set) var equalizer: EqualizerSnapshot
    @ObservationIgnored private var tap: AudioTapContext?
    @ObservationIgnored private weak var item: AVPlayerItem?
    /// Heard but not kept: a point being dragged, or the compare button held down.
    @ObservationIgnored private var previewed: String?
    /// Called when a change means what's playing now needs a tap that it may not be able to take.
    @ObservationIgnored var needsTapAgain: (() -> Void)?

    private var heard: String { previewed ?? equalizer.json }

    /// Whether anything has to work on the sound.
    var needsTap: Bool { Self.skipsSilence || CoreEqualizer.changesSound(equalizer.json) }

    private init() {
        equalizer = CoreEqualizer.state(UserDefaults.profile.string(forKey: Self.equalizerKey) ?? "")
    }

    /// Android's "Skip silence", off by default.
    static var skipsSilence: Bool { UserDefaults.profile.bool(forKey: skipSilenceKey) }

    /// Makes one change to the equalizer, keeps it and lets you hear it.
    func change(_ edit: (String) -> EqualizerSnapshot) {
        let before = needsTap
        previewed = nil
        equalizer = edit(equalizer.json)
        UserDefaults.profile.set(equalizer.json, forKey: Self.equalizerKey)
        if !before && needsTap { needsTapAgain?() }
        Task { await apply(to: item) }
    }

    /// Lets you hear `json` without keeping it; nil goes back to your own.
    func preview(_ json: String?) {
        guard json != previewed else { return }
        previewed = json
        Task { await apply(to: item) }
    }

    /// Takes up what a backup import or another window wrote.
    func reload() {
        let before = needsTap
        equalizer = CoreEqualizer.state(UserDefaults.profile.string(forKey: Self.equalizerKey) ?? "")
        if !before && needsTap {
            needsTapAgain?()
            Task { await apply(to: item) }
        }
    }

    /// Puts the tap on `item` when something wants it, and takes it off when nothing does.
    func apply(to item: AVPlayerItem?) async {
        guard let item else { return }
        self.item = item
        if let tap, tap.item === item {
            tap.update(json: heard)
            return
        }
        guard needsTap || previewed != nil, let track = try? await item.asset.loadTracks(withMediaType: .audio).first else { return }
        let context = AudioTapContext(item: item, json: heard)
        guard let mix = context.mix(for: track) else { return }
        item.audioMix = mix
        tap = context
        // It may have changed while the track was loading.
        context.update(json: heard)
    }

    /// Whether the sound at `seconds` of the current video is a silent stretch.
    func isSilent(at seconds: Double, in item: AVPlayerItem?) -> Bool {
        guard let tap, let item, tap.item === item else { return false }
        return tap.isSilent(at: seconds)
    }
}

/// What one item's tap works with. The audio thread and the main actor meet at `lock`.
private final class AudioTapContext: @unchecked Sendable {
    weak var item: AVPlayerItem?

    private let lock = NSLock()
    private var json: String
    private var sampleRate = 0
    private var filters: [Double] = []
    private var spatialLevel = 0
    private var silences: [(start: Double, end: Double)] = []

    // Only the audio thread touches these.
    private var history: [Double] = []
    private var isFloat = false
    private var spatial: SharedSpatial?
    /// Stays on once spatial sound has been heard, so turning it off glides.
    private var usedSpatial = false

    /// Android's player calls sound below 1024 of 32767 silence.
    private static let silenceLevel: Float = 1024.0 / 32767.0

    init(item: AVPlayerItem, json: String) {
        self.item = item
        self.json = json
    }

    func update(json: String) {
        let rate = lock.withLock { self.json = json; return sampleRate }
        guard rate > 0 else { return }
        design(json, rate)
    }

    func prepare(_ format: AudioStreamBasicDescription) {
        isFloat = format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && format.mBitsPerChannel == 32
        let rate = Int(format.mSampleRate)
        let json = lock.withLock { sampleRate = rate; return self.json }
        spatial = format.mChannelsPerFrame == 2 && rate > 0 ? SharedSpatial(sampleRate: Int32(rate)) : nil
        design(json, rate)
    }

    private func design(_ json: String, _ rate: Int) {
        let design = CoreEqualizer.filters(json, sampleRate: rate)
        let level = CoreEqualizer.spatialLevel(json)
        lock.withLock { filters = design; spatialLevel = level }
    }

    func isSilent(at seconds: Double) -> Bool {
        lock.withLock {
            // A short pause is left alone, and a little is kept at both ends of a long one.
            silences.contains { $0.end - $0.start > 0.3 && seconds > $0.start + 0.1 && seconds < $0.end - 0.1 }
        }
    }

    func process(_ list: UnsafeMutablePointer<AudioBufferList>, frames: Int, range: CMTimeRange) {
        guard isFloat, frames > 0 else { return }
        let buffers = UnsafeMutableAudioBufferListPointer(list)

        var peak: Float = 0
        for buffer in buffers {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            for i in 0..<Int(buffer.mDataByteSize) / MemoryLayout<Float>.size { peak = max(peak, abs(data[i])) }
        }
        let start = range.start.seconds, end = range.end.seconds
        if peak < Self.silenceLevel, start.isFinite, end.isFinite { noteSilence(start, end) }

        let (design, level) = lock.withLock { (filters, spatialLevel) }
        if level > 0 { usedSpatial = true }
        guard !design.isEmpty || usedSpatial else { return }
        let gain = design.first ?? 1
        let sections = design.isEmpty ? 0 : (design.count - 1) / 5
        let channels = buffers.reduce(0) { $0 + Int($1.mNumberChannels) }
        let needed = sections * channels * 4
        if history.count != needed { history = Array(repeating: 0, count: needed) }

        var channel = 0
        for buffer in buffers {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            let stride = Int(buffer.mNumberChannels)
            for offset in 0..<stride {
                for frame in 0..<frames {
                    var x = Double(data[frame * stride + offset])
                    for section in 0..<sections {
                        let c = 1 + section * 5
                        let h = (section * channels + channel) * 4
                        let y = design[c] * x + design[c + 1] * history[h] + design[c + 2] * history[h + 1]
                            - design[c + 3] * history[h + 2] - design[c + 4] * history[h + 3]
                        history[h + 1] = history[h]
                        history[h] = x
                        history[h + 3] = history[h + 2]
                        history[h + 2] = y
                        x = y
                    }
                    data[frame * stride + offset] = Float(x * gain)
                }
                channel += 1
            }
        }

        // Android's order: filters, preamp, spatial sound, then the knee.
        if usedSpatial { widen(buffers, frames: frames, level: level) }

        for buffer in buffers {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
            for i in 0..<frames * Int(buffer.mNumberChannels) { data[i] = Float(Self.softClip(Double(data[i]))) }
        }
    }

    /// Hands the two channels to Android's spatial stage, whether they're interleaved or apart.
    private func widen(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int, level: Int) {
        guard let spatial, let first = buffers.first?.mData?.assumingMemoryBound(to: Float.self) else { return }
        let left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>
        let stride: Int
        if buffers.count == 1, buffers[0].mNumberChannels == 2 {
            (left, right, stride) = (first, first + 1, 2)
        } else if buffers.count == 2, let second = buffers[1].mData?.assumingMemoryBound(to: Float.self) {
            (left, right, stride) = (first, second, 1)
        } else {
            return
        }
        spatial.process(wanted: Int32(level), left: Int64(Int(bitPattern: left)), right: Int64(Int(bitPattern: right)),
                        stride: Int32(stride), frames: Int32(frames))
    }

    /// Android's soft knee: bends towards full scale instead of clipping.
    private static func softClip(_ sample: Double) -> Double {
        let knee = 0.95
        let size = abs(sample)
        guard size > knee else { return sample }
        let shaped = knee + (1 - knee) * tanh((size - knee) / (1 - knee))
        return sample < 0 ? -shaped : shaped
    }

    private func noteSilence(_ start: Double, _ end: Double) {
        lock.withLock {
            if let last = silences.last, start >= last.start, start <= last.end + 0.05 {
                silences[silences.count - 1].end = max(last.end, end)
            } else {
                silences.append((start, end))
                if silences.count > 500 { silences.removeFirst() }
            }
        }
    }

    func mix(for track: AVAssetTrack) -> AVAudioMix? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(self).toOpaque(),
            init: { _, info, storage in storage.pointee = info },
            finalize: { tap in
                Unmanaged<AudioTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, _, format in
                Unmanaged<AudioTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap))
                    .takeUnretainedValue().prepare(format.pointee)
            },
            unprepare: nil,
            process: { tap, frames, _, list, framesOut, flagsOut in
                var range = CMTimeRange.invalid
                guard MTAudioProcessingTapGetSourceAudio(tap, frames, list, flagsOut, &range, framesOut) == noErr else { return }
                Unmanaged<AudioTapContext>.fromOpaque(MTAudioProcessingTapGetStorage(tap))
                    .takeUnretainedValue().process(list, frames: framesOut.pointee, range: range)
            }
        )
        var tap: MTAudioProcessingTap?
        guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects,
                                         &tap) == noErr, let tap else { return nil }
        let parameters = AVMutableAudioMixInputParameters(track: track)
        parameters.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [parameters]
        return mix
    }
}
