package io.github.aedev.flow.shared

import io.github.aedev.flow.data.audio.eq.AutoEqFormat
import io.github.aedev.flow.data.audio.eq.BuiltInEqPresets
import io.github.aedev.flow.data.audio.eq.EqBand
import io.github.aedev.flow.data.audio.eq.EqCurve
import io.github.aedev.flow.data.audio.eq.EqFilterMath
import io.github.aedev.flow.data.audio.eq.EqFilterType
import io.github.aedev.flow.data.audio.eq.EqLimits
import io.github.aedev.flow.data.audio.eq.EqMode
import io.github.aedev.flow.data.audio.eq.EqSpatialSound
import io.github.aedev.flow.data.audio.eq.EqState
import io.github.aedev.flow.data.audio.eq.GraphicEq
import io.github.aedev.flow.data.audio.eq.addBand
import io.github.aedev.flow.data.audio.eq.canSaveActive
import io.github.aedev.flow.data.audio.eq.changesSound
import io.github.aedev.flow.data.audio.eq.deletePreset
import io.github.aedev.flow.data.audio.eq.duplicatePreset
import io.github.aedev.flow.data.audio.eq.importPreset
import io.github.aedev.flow.data.audio.eq.isEdited
import io.github.aedev.flow.data.audio.eq.isNameAvailable
import io.github.aedev.flow.data.audio.eq.normalizedPresetName
import io.github.aedev.flow.data.audio.eq.presetCurve
import io.github.aedev.flow.data.audio.eq.processingSpec
import io.github.aedev.flow.data.audio.eq.removeBand
import io.github.aedev.flow.data.audio.eq.renamePreset
import io.github.aedev.flow.data.audio.eq.revert
import io.github.aedev.flow.data.audio.eq.roundToDecimals
import io.github.aedev.flow.data.audio.eq.sanitized
import io.github.aedev.flow.data.audio.eq.saveActive
import io.github.aedev.flow.data.audio.eq.saveActiveAs
import io.github.aedev.flow.data.audio.eq.selectPreset
import io.github.aedev.flow.data.audio.eq.userPreset
import io.github.aedev.flow.data.audio.eq.withActiveCurve
import io.github.aedev.flow.data.audio.eq.withBand
import io.github.aedev.flow.data.audio.eq.withBassBoost
import io.github.aedev.flow.data.audio.eq.withManualPreamp
import io.github.aedev.flow.shared.compat.R
import kotlin.math.pow
import kotlinx.serialization.json.Json

/** A preset in the list; only the ones you saved can be renamed or deleted. [summary] is Android's second line. */
class SharedEqPreset(val id: String, val name: String, val isYours: Boolean, val summary: String)

/** One filter; [type] is "PEAK", "LOW_SHELF", "HIGH_SHELF", "LOW_PASS" or "HIGH_PASS". */
class SharedEqBand(val frequency: Double, val gain: Double, val q: Double, val type: String, val enabled: Boolean)

/** The equalizer as it stands. [json] is what to store and hand back to change it. */
class SharedEqualizerState(
    val json: String,
    val enabled: Boolean,
    val graphic: Boolean,
    val presetId: String?,
    /** What the page calls what's playing: a preset's name, "Flat" or "Not saved". */
    val presetName: String,
    val presets: List<SharedEqPreset>,
    val bands: List<SharedEqBand>,
    /** The preamp you set yourself, used when auto preamp is off. */
    val preampDb: Double,
    /** What auto preamp takes off. */
    val autoPreampDb: Double,
    val autoPreamp: Boolean,
    val bassBoost: Double,
    /** "OFF", "LOW", "MEDIUM" or "HIGH". */
    val spatialSound: String,
    val edited: Boolean,
    val canSave: Boolean,
)

/** A file or pasted text read as a preset, waiting for a name. */
class SharedEqImport(
    val suggestedName: String,
    val bands: List<SharedEqBand>,
    val preampDb: Double,
    val skippedFilters: Int,
    val truncated: Boolean,
    val peakDb: Double,
)

/**
 * Android's equalizer state and filter design (data/audio/eq), and the rules of its
 * EqualizerViewModel. The player runs the filters; every change takes the stored JSON and
 * answers with the new state.
 */
object FlowEqualizer {
    private const val IMPORTED = "Imported"

    private val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
        coerceInputValues = true
    }

    private val builtInNames: List<String> get() = BuiltInEqPresets.all.map { R.text(it.nameRes) }

    private fun decode(raw: String): EqState =
        runCatching { json.decodeFromString(EqState.serializer(), raw) }.getOrNull()?.sanitized() ?: EqState()

    private fun shared(band: EqBand) = SharedEqBand(band.frequency, band.gain, band.q, band.type.name, band.enabled)

    private fun band(it: SharedEqBand) = EqBand(it.frequency, it.gain, it.q, filterType(it.type), it.enabled)

    private fun presetName(state: EqState): String {
        val id = state.active.presetId
        BuiltInEqPresets.byId(id)?.let { return R.text(it.nameRes) }
        state.userPreset(id)?.let { return it.name }
        val flat =
            if (state.mode == EqMode.PARAMETRIC) {
                state.active.curve.bands.isEmpty()
            } else {
                state.active.curve == GraphicEq.flatCurve()
            }
        return if (flat) "Flat" else "Not saved"
    }

    private fun describe(state: EqState): SharedEqualizerState {
        val builtIn = BuiltInEqPresets.all.map { SharedEqPreset(it.id, R.text(it.nameRes), false, "") }
        val yours = state.userPresets.map {
            val count = it.curve.bands.size
            val summary = when {
                it.imported -> IMPORTED
                it.mode == EqMode.GRAPHIC -> "Graphic"
                count == 1 -> "1 band"
                else -> "$count bands"
            }
            SharedEqPreset(it.id, it.name, true, summary)
        }
        return SharedEqualizerState(
            json = json.encodeToString(EqState.serializer(), state),
            enabled = state.enabled,
            graphic = state.mode == EqMode.GRAPHIC,
            presetId = state.active.presetId,
            presetName = presetName(state),
            presets = builtIn + yours,
            bands = state.active.curve.bands.map(::shared),
            preampDb = state.active.curve.preamp,
            autoPreampDb = state.copy(enabled = true, autoPreamp = true).processingSpec(bypass = false).preampDb,
            autoPreamp = state.autoPreamp,
            bassBoost = state.bassBoost,
            spatialSound = state.spatialSound.name,
            edited = state.isEdited,
            canSave = state.canSaveActive,
        )
    }

    fun state(raw: String): SharedEqualizerState = describe(decode(raw))

    fun setEnabled(raw: String, enabled: Boolean) = describe(decode(raw).copy(enabled = enabled))

    fun setGraphic(raw: String, graphic: Boolean) =
        describe(decode(raw).copy(mode = if (graphic) EqMode.GRAPHIC else EqMode.PARAMETRIC))

    fun selectPreset(raw: String, id: String) = describe(decode(raw).selectPreset(id))

    fun setBassBoost(raw: String, db: Double) = describe(decode(raw).withBassBoost(db.roundToDecimals(0)))

    fun setSpatialSound(raw: String, name: String) =
        describe(decode(raw).copy(spatialSound = EqSpatialSound.entries.firstOrNull { it.name == name } ?: EqSpatialSound.OFF))

    fun setPreamp(raw: String, db: Double) = describe(decode(raw).withManualPreamp(db.roundToDecimals(1)))

    fun setAutoPreamp(raw: String, on: Boolean) = describe(decode(raw).copy(autoPreamp = on))

    /** A graphic slider: the gain of the band at [index]. */
    fun setGraphicGain(raw: String, index: Int, gain: Double): SharedEqualizerState {
        val state = decode(raw)
        val gains = GraphicEq.gainsOf(state.graphic.curve).toMutableList()
        if (index !in gains.indices) return describe(state)
        gains[index] = gain.coerceIn(-GraphicEq.MAX_GAIN, GraphicEq.MAX_GAIN)
        return describe(state.withActiveCurve(GraphicEq.curveOf(gains, state.graphic.curve.preamp)))
    }

    fun setBand(raw: String, index: Int, frequency: Double, gain: Double, q: Double, type: String, enabled: Boolean) =
        describe(decode(raw).withBand(index, EqBand(frequency, gain, q, filterType(type), enabled)))

    fun addBand(raw: String, frequency: Double, gain: Double) =
        describe(decode(raw).addBand(EqBand(frequency = frequency.roundToDecimals(0), gain = gain.roundToDecimals(1))))

    fun removeBand(raw: String, index: Int) = describe(decode(raw).removeBand(index))

    fun revert(raw: String) = describe(decode(raw).revert())

    /** Android's "Reset": no bands, or a flat graphic curve. */
    fun reset(raw: String): SharedEqualizerState {
        val state = decode(raw)
        val curve = if (state.mode == EqMode.PARAMETRIC) state.active.curve.copy(bands = emptyList()) else GraphicEq.flatCurve()
        return describe(state.withActiveCurve(curve))
    }

    fun save(raw: String) = describe(decode(raw).saveActive())

    fun isNameAvailable(raw: String, name: String, exceptId: String?): Boolean =
        decode(raw).isNameAvailable(normalizedPresetName(name), builtInNames, exceptId)

    fun saveAs(raw: String, id: String, name: String): SharedEqualizerState {
        val state = decode(raw)
        val clean = normalizedPresetName(name)
        return describe(if (state.isNameAvailable(clean, builtInNames)) state.saveActiveAs(id, clean) else state)
    }

    fun rename(raw: String, id: String, name: String): SharedEqualizerState {
        val state = decode(raw)
        val clean = normalizedPresetName(name)
        return describe(if (state.isNameAvailable(clean, builtInNames, id)) state.renamePreset(id, clean) else state)
    }

    fun duplicate(raw: String, sourceId: String, newId: String, name: String): SharedEqualizerState {
        val state = decode(raw)
        val clean = normalizedPresetName(name)
        return describe(if (state.isNameAvailable(clean, builtInNames)) state.duplicatePreset(sourceId, newId, clean) else state)
    }

    fun deletePreset(raw: String, id: String) = describe(decode(raw).deletePreset(id).first)

    /** Null when the text holds no filter. [fileName] names the preset, made unique. */
    fun readImport(raw: String, text: String, fileName: String?): SharedEqImport? {
        val parsed = AutoEqFormat.parse(text)?.takeIf { it.curve.bands.isNotEmpty() } ?: return null
        val state = decode(raw)
        val base = normalizedPresetName(fileName ?: IMPORTED).ifEmpty { IMPORTED }
        var name = base
        var suffix = 2
        while (!state.isNameAvailable(name, builtInNames)) name = "$base ${suffix++}"
        return SharedEqImport(
            suggestedName = name,
            bands = parsed.curve.bands.map(::shared),
            preampDb = parsed.curve.preamp,
            skippedFilters = parsed.skippedFilters,
            truncated = parsed.truncatedFilters > 0,
            peakDb = EqFilterMath.peakDb(parsed.curve.bands),
        )
    }

    fun confirmImport(raw: String, id: String, name: String, text: String): SharedEqualizerState {
        val state = decode(raw)
        val clean = normalizedPresetName(name)
        val parsed = AutoEqFormat.parse(text)
        if (parsed == null || !state.isNameAvailable(clean, builtInNames)) return describe(state)
        return describe(state.importPreset(id, clean, parsed.curve))
    }

    /** The APO text for preset [presetId], or for what is playing when it is null. */
    fun exportText(raw: String, presetId: String?): String {
        val state = decode(raw)
        return AutoEqFormat.format(state.presetCurve(presetId) ?: state.active.curve)
    }

    /** The level [bands] apply at [points] + 1 places along the log axis, as Android's graph draws it. */
    fun response(bands: List<SharedEqBand>, points: Int): List<Double> {
        val filters = bands.map(::band)
        return List(points + 1) { EqFilterMath.magnitudeDb(filters, EqFilterMath.frequencyAt(it.toDouble() / points)) }
    }

    fun levelAt(bands: List<SharedEqBand>, frequency: Double): Double = EqFilterMath.magnitudeDb(bands.map(::band), frequency)

    /** The bass boost on its own, which the graph draws dashed. */
    fun bassShelf(db: Double) =
        SharedEqBand(EqLimits.BASS_BOOST_FREQUENCY, db, EqLimits.DEFAULT_SHELF_Q, "LOW_SHELF", true)

    fun frequencyAt(fraction: Double): Double = EqFilterMath.frequencyAt(fraction)

    fun fractionOf(frequency: Double): Double = EqFilterMath.fractionOf(frequency)

    fun defaultQ(type: String): Double = EqLimits.defaultQ(filterType(type))

    /** Whether the equalizer alters the signal at all. */
    fun changesSound(raw: String): Boolean = decode(raw).changesSound

    /** How wide the player should make stereo: 0 off, then low, medium, high. */
    fun spatialLevel(raw: String): Int {
        val state = decode(raw)
        return if (state.enabled) state.spatialSound.ordinal else 0
    }

    /**
     * What to run at [sampleRate]: the preamp as a linear gain, then five numbers (b0 b1 b2 a1 a2)
     * for each filter. Empty when no filter or preamp changes anything.
     */
    fun filters(raw: String, sampleRate: Int): List<Double> {
        val spec = decode(raw).processingSpec(bypass = false)
        if (!spec.enabled || sampleRate <= 0) return emptyList()
        val bands = spec.bands.filterNot { EqFilterMath.isBypassed(it, sampleRate) }
        val gain = 10.0.pow(spec.preampDb / 20.0)
        if (bands.isEmpty() && gain == 1.0) return emptyList()
        val design = DoubleArray(bands.size * EqFilterMath.COEFFICIENTS_PER_SECTION)
        bands.forEachIndexed { index, band ->
            EqFilterMath.design(band, sampleRate, design, index * EqFilterMath.COEFFICIENTS_PER_SECTION)
        }
        return listOf(gain) + design.toList()
    }

    private fun filterType(name: String) = EqFilterType.entries.firstOrNull { it.name == name } ?: EqFilterType.PEAK
}
