import AudioToolbox
import CoreAudio
import Foundation

/// The Mac's output volume, which stands for Android's media volume in "Play on".
enum SystemVolume {
    private static func device() -> AudioObjectID? {
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return status == noErr && id != kAudioObjectUnknown ? id : nil
    }

    private static var volumeAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                   mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    /// 0 to 100; 100 for an output with no volume of its own, as some screens' speakers.
    static func percent() -> Int {
        guard let device = device() else { return 100 }
        var address = volumeAddress
        var volume: Float32 = 1
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr else { return 100 }
        return Int((volume * 100).rounded())
    }

    static func set(percent: Int) {
        guard let device = device() else { return }
        var address = volumeAddress
        var volume = Float32(min(max(percent, 0), 100)) / 100
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &volume)
    }

    /// Calls `changed` when the volume of today's output moves. A switch to another output is
    /// picked up with the next message this Mac sends.
    static func watch(_ changed: @escaping @Sendable () -> Void) -> () -> Void {
        guard let device = device() else { return {} }
        var address = volumeAddress
        let block: AudioObjectPropertyListenerBlock = { _, _ in changed() }
        AudioObjectAddPropertyListenerBlock(device, &address, .main, block)
        return {
            var address = volumeAddress
            AudioObjectRemovePropertyListenerBlock(device, &address, .main, block)
        }
    }
}
