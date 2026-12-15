package compat

import io.github.aedev.flow.shared.compat.BreakIterator
import io.github.aedev.flow.shared.compat.Calendar
import io.github.aedev.flow.shared.compat.Character
import io.github.aedev.flow.shared.compat.Locale
import io.github.aedev.flow.shared.compat.appendCodePoint
import io.github.aedev.flow.shared.compat.codePointCount
import io.github.aedev.flow.shared.compat.merge
import kotlin.test.Test
import kotlin.test.assertEquals

/** The Mac stand-ins for java.lang.Character, checked against the real thing. */
class CharacterTests {
    @Test
    fun categoriesMatchJavaAcrossTheBmp() {
        for (cp in 0 until 0x10000) {
            assertEquals(java.lang.Character.getType(cp), Character.getType(cp), "U+%04X".format(cp))
        }
    }

    /** Only the scripts FlowNeuro asks about need to agree with the JVM. */
    @Test
    fun scriptsMatchJavaForTheOnesFlowNeuroUses() {
        val checked = Character.UnicodeScript.entries.map { it.name }.toSet() - "COMMON" - "UNKNOWN"
        val mismatches = mutableListOf<String>()
        // The table is generated from JDK 21 (Unicode 15.1). A newer JDK also knows characters added
        // since, which the table leaves as COMMON; those aren't mistakes, so only older ones count.
        val newerJdk = Runtime.version().feature() > 21
        for (cp in 0..0x10FFFF) {
            val jdk = java.lang.Character.UnicodeScript.of(cp).name
            val ours = Character.UnicodeScript.of(cp).name
            if (newerJdk && (ours == "COMMON" || ours == "UNKNOWN")) continue
            if ((jdk in checked || ours in checked) && jdk != ours) mismatches += "U+%04X java=%s ours=%s".format(cp, jdk, ours)
        }
        assertEquals(emptyList(), mismatches.take(20))
    }

    @Test
    fun surrogatePairs() {
        val text = "a😀b"
        assertEquals(0x1F600, Character.codePointAt(text, 1))
        assertEquals(0x1F600, Character.codePointBefore(text, 3))
        assertEquals(3, text.codePointCount(0, text.length))
        assertEquals("😀", StringBuilder().appendCodePoint(0x1F600).toString())
    }

    @Test
    fun wordBreaksMatchJava() {
        val text = "Minecraft redstone, part 2: the end!"
        val breaks = BreakIterator.getWordInstance(Locale.ROOT)
        breaks.setText(text)
        val ours = generateSequence(breaks.first()) { breaks.next().takeIf { it != BreakIterator.DONE } }.toList()
        val jdk = java.text.BreakIterator.getWordInstance(java.util.Locale.ROOT)
        jdk.setText(text)
        val theirs = generateSequence(jdk.first()) { jdk.next().takeIf { it != java.text.BreakIterator.DONE } }.toList()
        assertEquals(theirs, ours)
    }

    @Test
    fun calendarMatchesJava() {
        val ours = Calendar.getInstance()
        val theirs = java.util.Calendar.getInstance()
        assertEquals(theirs.get(java.util.Calendar.YEAR), ours.get(Calendar.YEAR))
        assertEquals(theirs.get(java.util.Calendar.DAY_OF_WEEK), ours.get(Calendar.DAY_OF_WEEK))
        assertEquals(theirs.get(java.util.Calendar.HOUR_OF_DAY), ours.get(Calendar.HOUR_OF_DAY))
    }

    @Test
    fun mergeAddsOrCombines() {
        val counts = mutableMapOf("a" to 1)
        counts.merge("a", 2, Int::plus)
        counts.merge("b", 5, Int::plus)
        assertEquals(mapOf("a" to 3, "b" to 5), counts)
    }
}
