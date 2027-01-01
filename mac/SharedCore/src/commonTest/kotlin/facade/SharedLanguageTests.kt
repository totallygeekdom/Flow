package io.github.aedev.flow.shared

import io.github.aedev.flow.innertube.YouTube
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class SharedLanguageTests {
    @Test
    fun appliesTheChosenLanguageAndReadsOembedTitles() {
        KeyValueStore.set("contentLanguage", "ja")
        FlowLanguage.apply()
        assertEquals("ja", YouTube.locale.hl)
        KeyValueStore.set("contentLanguage", null)
        assertEquals("Titre", FlowOriginalTitles.parse("""{"title":" Titre ","type":"video"}"""))
        assertNull(FlowOriginalTitles.parse("Not Found"))
    }
}
