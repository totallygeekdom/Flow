package facade

import io.github.aedev.flow.shared.FlowEqualizer
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class EqualizerTests {
    @Test
    fun flatChangesNothingAndBassBoostAddsAFilter() {
        assertTrue(FlowEqualizer.filters("", 48_000).isEmpty())
        val boosted = FlowEqualizer.setBassBoost("", 6.0)
        val filters = FlowEqualizer.filters(boosted.json, 48_000)
        assertEquals(6, filters.size)
        // Auto preamp turns the whole thing down by about the boost.
        assertTrue(filters.first() < 0.6)
    }

    @Test
    fun savedPresetComesBackFromTheStoredJson() {
        val graphic = FlowEqualizer.setGraphic("", true)
        assertEquals(10, graphic.bands.size)
        val moved = FlowEqualizer.setGraphicGain(graphic.json, 0, 4.0)
        assertTrue(moved.edited)
        val saved = FlowEqualizer.saveAs(moved.json, "user:1", "Mine")
        assertEquals("user:1", FlowEqualizer.state(saved.json).presetId)
        assertEquals(4.0, FlowEqualizer.state(saved.json).bands.first().gain)
    }

    @Test
    fun importsAnAutoEqFileAndExportsItAgain() {
        val text = "Preamp: -6.1 dB\nFilter 1: ON PK Fc 105 Hz Gain -2.3 dB Q 0.70\nFilter 2: ON LSC Fc 1,000 Hz Gain 5.5 dB Q 0.7"
        val preview = FlowEqualizer.readImport("", text, "Rock")!!
        // A built-in already has the name.
        assertEquals("Rock 2", preview.suggestedName)
        assertEquals(2, preview.bands.size)
        val imported = FlowEqualizer.confirmImport("", "user:1", preview.suggestedName, text)
        assertEquals("Imported", imported.presets.last().summary)
        val exported = FlowEqualizer.exportText(imported.json, "user:1")
        assertEquals(
            "Preamp: -6.1 dB\nFilter 1: ON PK Fc 105 Hz Gain -2.3 dB Q 0.700\nFilter 2: ON LSC Fc 1000 Hz Gain 5.5 dB Q 0.700\n",
            exported,
        )
        assertNull(FlowEqualizer.readImport("", "nothing here", null))
    }

    @Test
    fun renamesAndDuplicatesButNeverTakesAUsedName() {
        val saved = FlowEqualizer.saveAs(FlowEqualizer.setBassBoost("", 3.0).json, "user:1", "Mine")
        assertEquals("Mine", FlowEqualizer.rename(saved.json, "user:1", "flat").presetName)
        val renamed = FlowEqualizer.rename(saved.json, "user:1", "Yours")
        assertEquals("Yours", renamed.presetName)
        val copied = FlowEqualizer.duplicate(renamed.json, "user:1", "user:2", "Yours copy")
        assertEquals(listOf("Yours", "Yours copy"), copied.presets.filter { it.isYours }.map { it.name })
        assertTrue(FlowEqualizer.duplicate(copied.json, "user:1", "user:3", "YOURS").presets.size == copied.presets.size)
    }

    @Test
    fun spatialSoundCountsAsAChangeOnlyWhileTheEqualizerIsOn() {
        val wide = FlowEqualizer.setSpatialSound("", "MEDIUM")
        assertTrue(FlowEqualizer.changesSound(wide.json))
        assertEquals(2, FlowEqualizer.spatialLevel(wide.json))
        assertEquals(0, FlowEqualizer.spatialLevel(FlowEqualizer.setEnabled(wide.json, false).json))
    }
}
