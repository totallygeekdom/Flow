package io.github.aedev.flow.shared

import io.github.aedev.flow.data.audio.eq.BuiltInEqPresets
import io.github.aedev.flow.data.audio.eq.EqBand
import io.github.aedev.flow.data.audio.eq.EqFilterMath
import io.github.aedev.flow.data.audio.eq.EqFilterType
import io.github.aedev.flow.data.audio.eq.EqMode
import io.github.aedev.flow.data.audio.eq.EqState
import io.github.aedev.flow.data.audio.eq.GraphicEq
import io.github.aedev.flow.data.audio.eq.addBand
import io.github.aedev.flow.data.audio.eq.canSaveActive
import io.github.aedev.flow.data.audio.eq.deletePreset
import io.github.aedev.flow.data.audio.eq.isEdited
import io.github.aedev.flow.data.audio.eq.processingSpec
import io.github.aedev.flow.data.audio.eq.removeBand
import io.github.aedev.flow.data.audio.eq.revert
import io.github.aedev.flow.data.audio.eq.sanitized
import io.github.aedev.flow.data.audio.eq.saveActive
import io.github.aedev.flow.data.audio.eq.saveActiveAs
import io.github.aedev.flow.data.audio.eq.selectPreset
import io.github.aedev.flow.data.audio.eq.withActiveCurve
import io.github.aedev.flow.data.audio.eq.withBand
import io.github.aedev.flow.data.audio.eq.withBassBoost
import io.github.aedev.flow.data.audio.eq.withManualPreamp
import kotlin.math.pow
import kotlinx.serialization.json.Json

/** A preset in the list; only the ones you saved can be deleted. */
class SharedEqPreset(val id: String, val name: String, val isYours: Boolean)

/** One filter; [type] is "PEAK", "LOW_SHELF", "HIGH_SHELF", "LOW_PASS" or "HIGH_PASS". */
class SharedEqBand(val frequency: Double, val gain: Double, val q: Double, val type: String, val enabled: Boolean)

/** The equalizer as it stands. [json] is what to store and hand back to change it. */
class SharedEqualizerState(
    val json: String,
    val enabled: Boolean,
    val graphic: Boolean,
    val presetId: String?,
    val presets: List<SharedEqPreset>,
    val bands: List<SharedEqBand>,
    val preampDb: Double,
    val autoPreamp: Boolean,
    val bassBoost: Double,
    val edited: Boolean,
    val canSave: Boolean,
)

/**
 * Android's equalizer state and filter design (data/audio/eq). The player runs the filters;
 * every change takes the stored JSON and answers with the new state.
 */
object FlowEqualizer {
    private val json = Json {
        ignoreUnknownKeys = true
        encodeDefaults = true
        coerceInputValues = true
    }

    private fun decode(raw: String): EqState =
        runCatching { json.decodeFromString(EqState.serializer(), raw) }.getOrNull()?.sanitized() ?: EqState()

    private fun describe(state: EqState): SharedEqualizerState {
        val mode = state.mode
        val builtIn = BuiltInEqPresets.all
            .filter { mode == EqMode.PARAMETRIC || it.curve.bands.isNotEmpty() || it.id == BuiltInEqPresets.FLAT_ID }
            .map { SharedEqPreset(it.id, it.legacyName, false) }
        val yours = state.userPresets.filter { it.mode == mode }.map { SharedEqPreset(it.id, it.name, true) }
        val bands = state.active.curve.bands
        return SharedEqualizerState(
            json = json.encodeToString(EqState.serializer(), state),
            enabled = state.enabled,
            graphic = mode == EqMode.GRAPHIC,
            presetId = state.active.presetId,
            presets = builtIn + yours,
            bands = bands.map { SharedEqBand(it.frequency, it.gain, it.q, it.type.name, it.enabled) },
            preampDb = state.processingSpec(bypass = false).preampDb,
            autoPreamp = state.autoPreamp,
            bassBoost = state.bassBoost,
            edited = state.isEdited,
            canSave = state.canSaveActive,
        )
    }

    fun state(raw: String): SharedEqualizerState = describe(decode(raw))

    fun setEnabled(raw: String, enabled: Boolean) = describe(decode(raw).copy(enabled = enabled))

    fun setGraphic(raw: String, graphic: Boolean) =
        describe(decode(raw).copy(mode = if (graphic) EqMode.GRAPHIC else EqMode.PARAMETRIC))

    fun selectPreset(raw: String, id: String) = describe(decode(raw).selectPreset(id))

    fun setBassBoost(raw: String, db: Double) = describe(decode(raw).withBassBoost(db))

    fun setPreamp(raw: String, db: Double) = describe(decode(raw).copy(autoPreamp = false).withManualPreamp(db))

    fun setAutoPreamp(raw: String, on: Boolean) = describe(decode(raw).copy(autoPreamp = on))

    /** A graphic slider: the gain of the band at [index]. */
    fun setGraphicGain(raw: String, index: Int, gain: Double): SharedEqualizerState {
        val state = decode(raw)
        val gains = GraphicEq.gainsOf(state.active.curve).toMutableList()
        if (index !in gains.indices) return describe(state)
        gains[index] = gain
        return describe(state.withActiveCurve(GraphicEq.curveOf(gains, state.active.curve.preamp)))
    }

    fun setBand(raw: String, index: Int, frequency: Double, gain: Double, q: Double, type: String, enabled: Boolean) =
        describe(decode(raw).withBand(index, EqBand(frequency, gain, q, filterType(type), enabled)))

    fun addBand(raw: String) = describe(decode(raw).addBand(EqBand(frequency = 1_000.0)))

    fun removeBand(raw: String, index: Int) = describe(decode(raw).removeBand(index))

    fun revert(raw: String) = describe(decode(raw).revert())

    fun save(raw: String) = describe(decode(raw).saveActive())

    fun saveAs(raw: String, id: String, name: String) = describe(decode(raw).saveActiveAs(id, name.trim()))

    fun deletePreset(raw: String, id: String) = describe(decode(raw).deletePreset(id).first)

    /**
     * What to run at [sampleRate]: the preamp as a linear gain, then five numbers (b0 b1 b2 a1 a2)
     * for each filter. Empty when the equalizer changes nothing.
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
