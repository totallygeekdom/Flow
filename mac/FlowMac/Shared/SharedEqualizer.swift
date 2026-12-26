import FlowShared
import Foundation

/// The equalizer as Android keeps it, in Swift's words.
struct EqualizerSnapshot {
    struct Preset: Identifiable {
        let id: String
        let name: String
        let isYours: Bool
        /// "Imported", "Graphic" or how many bands.
        let summary: String
    }

    struct Band: Equatable {
        var frequency: Double
        var gain: Double
        var q: Double
        var type: String
        var isOn: Bool

        var hasGain: Bool { ["PEAK", "LOW_SHELF", "HIGH_SHELF"].contains(type) }
    }

    let json: String
    let enabled: Bool
    let graphic: Bool
    let presetID: String?
    let presetName: String
    let presets: [Preset]
    let bands: [Band]
    let preamp: Double
    let autoPreampDb: Double
    let autoPreamp: Bool
    let bassBoost: Double
    let spatialSound: String
    let edited: Bool
    let canSave: Bool

    fileprivate init(_ state: SharedEqualizerState) {
        json = state.json
        enabled = state.enabled
        graphic = state.graphic
        presetID = state.presetId
        presetName = state.presetName
        presets = state.presets.map { Preset(id: $0.id, name: $0.name, isYours: $0.isYours, summary: $0.summary) }
        bands = state.bands.map(Band.init)
        preamp = state.preampDb
        autoPreampDb = state.autoPreampDb
        autoPreamp = state.autoPreamp
        bassBoost = state.bassBoost
        spatialSound = state.spatialSound
        edited = state.edited
        canSave = state.canSave
    }
}

extension EqualizerSnapshot.Band {
    fileprivate init(_ band: SharedEqBand) {
        self.init(frequency: band.frequency, gain: band.gain, q: band.q, type: band.type, isOn: band.enabled)
    }

    fileprivate var shared: SharedEqBand {
        SharedEqBand(frequency: frequency, gain: gain, q: q, type: type, enabled: isOn)
    }
}

/// A file or pasted text read as a preset, not saved yet.
struct EqualizerImport: Identifiable {
    let id = UUID()
    let text: String
    let suggestedName: String
    let bands: [EqualizerSnapshot.Band]
    let preamp: Double
    let skipped: Int
    let truncated: Bool
    let peak: Double
}

/// Calls into Flow's equalizer: each change takes the stored JSON and answers with the new state.
enum CoreEqualizer {
    private static var shared: FlowEqualizer { FlowEqualizer.shared }

    static func state(_ json: String) -> EqualizerSnapshot { .init(shared.state(raw: json)) }
    static func setEnabled(_ json: String, _ on: Bool) -> EqualizerSnapshot { .init(shared.setEnabled(raw: json, enabled: on)) }
    static func setGraphic(_ json: String, _ on: Bool) -> EqualizerSnapshot { .init(shared.setGraphic(raw: json, graphic: on)) }
    static func selectPreset(_ json: String, _ id: String) -> EqualizerSnapshot { .init(shared.selectPreset(raw: json, id: id)) }
    static func setBassBoost(_ json: String, _ db: Double) -> EqualizerSnapshot { .init(shared.setBassBoost(raw: json, db: db)) }
    static func setSpatialSound(_ json: String, _ name: String) -> EqualizerSnapshot {
        .init(shared.setSpatialSound(raw: json, name: name))
    }
    static func setPreamp(_ json: String, _ db: Double) -> EqualizerSnapshot { .init(shared.setPreamp(raw: json, db: db)) }
    static func setAutoPreamp(_ json: String, _ on: Bool) -> EqualizerSnapshot { .init(shared.setAutoPreamp(raw: json, on: on)) }
    static func setGraphicGain(_ json: String, _ index: Int, _ gain: Double) -> EqualizerSnapshot {
        .init(shared.setGraphicGain(raw: json, index: Int32(index), gain: gain))
    }
    static func setBand(_ json: String, _ index: Int, _ band: EqualizerSnapshot.Band) -> EqualizerSnapshot {
        .init(shared.setBand(raw: json, index: Int32(index), frequency: band.frequency, gain: band.gain,
                             q: band.q, type: band.type, enabled: band.isOn))
    }
    static func addBand(_ json: String, frequency: Double = 1_000, gain: Double = 0) -> EqualizerSnapshot {
        .init(shared.addBand(raw: json, frequency: frequency, gain: gain))
    }
    static func removeBand(_ json: String, _ index: Int) -> EqualizerSnapshot { .init(shared.removeBand(raw: json, index: Int32(index))) }
    static func revert(_ json: String) -> EqualizerSnapshot { .init(shared.revert(raw: json)) }
    static func reset(_ json: String) -> EqualizerSnapshot { .init(shared.reset(raw: json)) }
    static func save(_ json: String) -> EqualizerSnapshot { .init(shared.save(raw: json)) }

    private static func newPresetID() -> String { "user:\(UUID().uuidString.lowercased())" }

    static func isNameAvailable(_ json: String, _ name: String, except: String? = nil) -> Bool {
        shared.isNameAvailable(raw: json, name: name, exceptId: except)
    }
    static func saveAs(_ json: String, name: String) -> EqualizerSnapshot {
        .init(shared.saveAs(raw: json, id: newPresetID(), name: name))
    }
    static func rename(_ json: String, _ id: String, name: String) -> EqualizerSnapshot {
        .init(shared.rename(raw: json, id: id, name: name))
    }
    static func duplicate(_ json: String, _ id: String, name: String) -> EqualizerSnapshot {
        .init(shared.duplicate(raw: json, sourceId: id, newId: newPresetID(), name: name))
    }
    static func deletePreset(_ json: String, _ id: String) -> EqualizerSnapshot { .init(shared.deletePreset(raw: json, id: id)) }

    /// Nil when the text holds no filter.
    static func readImport(_ json: String, text: String, fileName: String?) -> EqualizerImport? {
        guard let found = shared.readImport(raw: json, text: text, fileName: fileName) else { return nil }
        return EqualizerImport(text: text, suggestedName: found.suggestedName,
                               bands: found.bands.map(EqualizerSnapshot.Band.init),
                               preamp: found.preampDb, skipped: Int(found.skippedFilters),
                               truncated: found.truncated, peak: found.peakDb)
    }
    static func confirmImport(_ json: String, _ found: EqualizerImport, name: String) -> EqualizerSnapshot {
        .init(shared.confirmImport(raw: json, id: newPresetID(), name: name, text: found.text))
    }
    /// EqualizerAPO text for one preset, or for what's playing.
    static func exportText(_ json: String, preset: String? = nil) -> String {
        shared.exportText(raw: json, presetId: preset)
    }

    static func response(_ bands: [EqualizerSnapshot.Band], points: Int) -> [Double] {
        shared.response(bands: bands.map(\.shared), points: Int32(points)).map(\.doubleValue)
    }
    static func bassResponse(_ db: Double, points: Int) -> [Double] {
        shared.response(bands: [shared.bassShelf(db: db)], points: Int32(points)).map(\.doubleValue)
    }
    static func level(_ bands: [EqualizerSnapshot.Band], at frequency: Double) -> Double {
        shared.levelAt(bands: bands.map(\.shared), frequency: frequency)
    }
    static func frequency(at fraction: Double) -> Double { shared.frequencyAt(fraction: fraction) }
    static func fraction(of frequency: Double) -> Double { shared.fractionOf(frequency: frequency) }
    static func defaultQ(_ type: String) -> Double { shared.defaultQ(type: type) }

    static func changesSound(_ json: String) -> Bool { shared.changesSound(raw: json) }
    static func spatialLevel(_ json: String) -> Int { Int(shared.spatialLevel(raw: json)) }

    /// The preamp then five numbers per filter; empty when nothing changes.
    static func filters(_ json: String, sampleRate: Int) -> [Double] {
        shared.filters(raw: json, sampleRate: Int32(sampleRate)).map(\.doubleValue)
    }
}
