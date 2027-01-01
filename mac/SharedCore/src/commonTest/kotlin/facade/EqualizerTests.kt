package facade

import io.github.aedev.flow.shared.FlowEqualizer
import kotlin.test.Test
import kotlin.test.assertEquals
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
}
