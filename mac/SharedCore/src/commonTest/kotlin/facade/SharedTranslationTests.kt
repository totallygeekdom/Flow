package io.github.aedev.flow.shared

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class SharedTranslationTests {
    @Test
    fun addressFollowsAndroidsRules() {
        assertEquals("https://translate.example.com/", FlowTranslation.normalizeUrl(" translate.example.com "))
        assertEquals("http://192.168.1.5:5000/", FlowTranslation.normalizeUrl("http://192.168.1.5:5000"))
        assertNull(FlowTranslation.normalizeUrl("http://translate.example.com"))
        assertNull(FlowTranslation.normalizeUrl("https://translate.example.com/?key=1"))
        assertNull(FlowTranslation.normalizeUrl(""))
    }

    @Test
    fun languageCodes() {
        assertEquals("zt", FlowTranslation.targetCode("zh-TW", lingva = false))
        assertEquals("iw", FlowTranslation.targetCode("he", lingva = true))
        assertEquals("en", FlowTranslation.targetCode("en-GB", lingva = false))
    }
}
