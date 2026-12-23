package facade

import io.github.aedev.flow.data.model.SponsorBlockSegment
import io.github.aedev.flow.shared.Sha256
import io.github.aedev.flow.shared.SharedSponsorBlock
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class SharedSponsorBlockTests {
    private fun segment(uuid: String, category: String, start: Float, end: Float) =
        SponsorBlockSegment(category, listOf(start, end), uuid, "skip")

    private fun loaded(vararg actions: Pair<String, String>): SharedSponsorBlock {
        val block = SharedSponsorBlock()
        block.configure(enabled = false, startsOff = false, actions = mapOf(*actions))
        block.loadForTest("video", listOf(segment("a", "sponsor", 10f, 20f), segment("b", "filler", 30f, 40f)))
        block.configure(enabled = true, startsOff = false, actions = mapOf(*actions))
        return block
    }

    @Test
    fun skipsSponsorsOnceEachVisit() {
        val block = loaded()
        assertEquals(-1L, block.tick(5_000).seekToMs)
        val hit = block.tick(10_500)
        assertEquals(20_000L, hit.seekToMs)
        assertEquals("sponsor", hit.skippedCategory)
        assertEquals(-1L, block.tick(10_600).seekToMs)
        assertEquals(-1L, block.tick(31_000).seekToMs)
    }

    @Test
    fun offersAButtonWhenAsked() {
        val block = loaded("sponsor" to "SKIP_BUTTON")
        assertEquals(-1L, block.tick(12_000).seekToMs)
        assertEquals("a", block.buttonSegment(12_000, false)?.uuid)
        assertEquals(20_000L, block.useButton("a"))
        assertNull(block.buttonSegment(12_000, false))
    }

    @Test
    fun hashMatchesTheStandard() {
        val hex = Sha256.digest("abc".encodeToByteArray()).joinToString("") { (it.toInt() and 0xff).toString(16).padStart(2, '0') }
        assertEquals("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", hex)
    }
}
