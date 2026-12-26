import AVFoundation
import MediaToolbox
import Observation

/// The equalizer and "Skip silence", run on the sound as it plays through an audio tap.
/// Live streams (HLS) carry no track to tap, so neither reaches them.
@Observable
@MainActor
final class AudioEffects {
    static let shared = AudioEffects()

    private static let equalizerKey = "eqStateJson"
    static let skipSilenceKey = "skipSilenceEnabled"

    private(set) var equalizer: EqualizerSnapshot
    @ObservationIgnored private var tap: AudioTapContext?
    @ObservationIgnored private weak var item: AVPlayerItem?

    private init() {
        equalizer = CoreEqualizer.state(UserDefaults.standard.string(forKey: Self.equalizerKey) ?? "")
    }

    /// Android's "Skip silence", off by default.
    static var skipsSilence: Bool { UserDefaults.standard.bool(forKey: skipSilenceKey) }

    /// Makes one change to the equalizer, keeps it and lets you hear it.
    func change(_ edit: (String) -> EqualizerSnapshot) {
        equalizer = edit(equalizer.json)
        UserDefaults.standard.set(equalizer.json, forKey: Self.equalizerKey)
        Task { await apply(to: item) }
    }

    /// Takes up what a backup import or another window wrote.
    func reload() {
        equalizer = CoreEqualizer.state(UserDefaults.standard.string(forKey: Self.equalizerKey) ?? "")
    }

    /// Puts the tap on `item` when something wants it, and takes it off when nothing does.
    func apply(to item: AVPlayerItem?) async {
        guard let item else { return }
        self.item = item
        let json = equalizer.json
        let wanted = Self.skipsSilence || !CoreEqualizer.filters(json, sampleRate: 44_100).isEmpty
        if let tap, tap.item === item {
            tap.update(json: json)
            return
        }
        guard wanted, let track = try? await item.asset.loadTracks(withMediaType: .audio).first else { return }
        let context = AudioTapContext(item: item, json: json)
        guard let mix = context.mix(for: track) else { return }
        item.audioMix = mix
        tap = context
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
    private var silences: [(start: Double, end: Double)] = []

    // Only the audio thread touches these.
    private var history: [Double] = []
    private var isFloat = false

    /// Android's player calls sound below 1024 of 32767 silence.
    private static let silenceLevel: Float = 1024.0 / 32767.0

    init(item: AVPlayerItem, json: String) {
        self.item = item
        self.json = json
    }

    func update(json: String) {
        let rate = lock.withLock { self.json = json; return sampleRate }
        guard rate > 0 else { return }
        let design = CoreEqualizer.filters(json, sampleRate: rate)
        lock.withLock { filters = design }
    }

    func prepare(_ format: AudioStreamBasicDescription) {
        isFloat = format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && format.mBitsPerChannel == 32
        let rate = Int(format.mSampleRate)
        let json = lock.withLock { sampleRate = rate; return self.json }
        let design = CoreEqualizer.filters(json, sampleRate: rate)
        lock.withLock { filters = design }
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

        let design = lock.withLock { filters }
        guard !design.isEmpty else { return }
        let sections = (design.count - 1) / 5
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
                    data[frame * stride + offset] = Float(Self.softClip(x * design[0]))
                }
                channel += 1
            }
        }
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
