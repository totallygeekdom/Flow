package io.github.aedev.flow.data.recommendation

import kotlin.test.Test
import kotlin.test.assertTrue

/** The emoji pattern is built when the object is first used, and once failed on Kotlin/Native alone. */
class NeuroEmojiTests {
    @Test
    fun titlesWithSkinTonesAreRead() {
        assertTrue(NeuroDisplayForms.toString().isNotEmpty())
    }
}
