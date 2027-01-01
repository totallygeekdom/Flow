import FlowShared
import Foundation

/// The equalizer as Android keeps it, in Swift's words.
struct EqualizerSnapshot {
    struct Preset: Identifiable {
        let id: String
        let name: String
        let isYours: Bool
    }

    struct Band {
        var frequency: Double
        var gain: Double
        var q: Double
        var type: String
        var isOn: Bool
    }

    let json: String
    let enabled: Bool
    let graphic: Bool
    let presetID: String?
    let presets: [Preset]
    let bands: [Band]
    let preamp: Double
    let autoPreamp: Bool
    let bassBoost: Double
    let edited: Bool
    let canSave: Bool

    fileprivate init(_ state: SharedEqualizerState) {
        json = state.json
        enabled = state.enabled
        graphic = state.graphic
        presetID = state.presetId
        presets = state.presets.map { Preset(id: $0.id, name: $0.name, isYours: $0.isYours) }
        bands = state.bands.map { Band(frequency: $0.frequency, gain: $0.gain, q: $0.q, type: $0.type, isOn: $0.enabled) }
        preamp = state.preampDb
        autoPreamp = state.autoPreamp
        bassBoost = state.bassBoost
        edited = state.edited
        canSave = state.canSave
    }
}

/// Calls into Flow's equalizer: each change takes the stored JSON and answers with the new state.
enum CoreEqualizer {
    private static var shared: FlowEqualizer { FlowEqualizer.shared }

    static func state(_ json: String) -> EqualizerSnapshot { .init(shared.state(raw: json)) }
    static func setEnabled(_ json: String, _ on: Bool) -> EqualizerSnapshot { .init(shared.setEnabled(raw: json, enabled: on)) }
    static func setGraphic(_ json: String, _ on: Bool) -> EqualizerSnapshot { .init(shared.setGraphic(raw: json, graphic: on)) }
    static func selectPreset(_ json: String, _ id: String) -> EqualizerSnapshot { .init(shared.selectPreset(raw: json, id: id)) }
    static func setBassBoost(_ json: String, _ db: Double) -> EqualizerSnapshot { .init(shared.setBassBoost(raw: json, db: db)) }
    static func setPreamp(_ json: String, _ db: Double) -> EqualizerSnapshot { .init(shared.setPreamp(raw: json, db: db)) }
    static func setAutoPreamp(_ json: String, _ on: Bool) -> EqualizerSnapshot { .init(shared.setAutoPreamp(raw: json, on: on)) }
    static func setGraphicGain(_ json: String, _ index: Int, _ gain: Double) -> EqualizerSnapshot {
        .init(shared.setGraphicGain(raw: json, index: Int32(index), gain: gain))
    }
    static func setBand(_ json: String, _ index: Int, _ band: EqualizerSnapshot.Band) -> EqualizerSnapshot {
        .init(shared.setBand(raw: json, index: Int32(index), frequency: band.frequency, gain: band.gain,
                             q: band.q, type: band.type, enabled: band.isOn))
    }
    static func addBand(_ json: String) -> EqualizerSnapshot { .init(shared.addBand(raw: json)) }
    static func removeBand(_ json: String, _ index: Int) -> EqualizerSnapshot { .init(shared.removeBand(raw: json, index: Int32(index))) }
    static func revert(_ json: String) -> EqualizerSnapshot { .init(shared.revert(raw: json)) }
    static func save(_ json: String) -> EqualizerSnapshot { .init(shared.save(raw: json)) }
    static func saveAs(_ json: String, name: String) -> EqualizerSnapshot {
        .init(shared.saveAs(raw: json, id: "user:\(UUID().uuidString.lowercased())", name: name))
    }
    static func deletePreset(_ json: String, _ id: String) -> EqualizerSnapshot { .init(shared.deletePreset(raw: json, id: id)) }

    /// The preamp then five numbers per filter; empty when nothing changes.
    static func filters(_ json: String, sampleRate: Int) -> [Double] {
        shared.filters(raw: json, sampleRate: Int32(sampleRate)).map(\.doubleValue)
    }
}
