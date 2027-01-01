package neuro

import io.github.aedev.flow.data.recommendation.FlowNeuroEngine
import io.github.aedev.flow.shared.compat.Context
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.SharedInteraction
import io.github.aedev.flow.shared.SharedNeuro
import io.github.aedev.flow.shared.SharedVideo
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking

/** Android's FlowNeuro, run through the Mac facade on the JVM, learning and ranking offline. */
class SharedNeuroTests {
    /** SharedNeuro starts once per process, so every test shares one folder. */
    private val dir: String get() = shared

    private fun video(id: String, title: String, channel: String) =
        SharedVideo(id, title, channel, "UC$channel", "", 600, 10_000, "1 day ago", false, false)

    @Test
    fun learnsAndRanks() = runBlocking {
        SharedNeuro.start(dir)
        // Other tests in the same process teach the same brain.
        SharedNeuro.reset()
        val redstone = (1..6).map { video("r$it", "Minecraft redstone computer tutorial part $it", "Redstoner") }
        redstone.forEach { SharedNeuro.record(it, SharedInteraction.WATCHED, 0.95f, "Building logic gates with redstone in Minecraft survival") }
        SharedNeuro.record(video("c1", "Easy pasta carbonara recipe", "Chef"), SharedInteraction.SKIPPED, 0.03f, "")
        assertTrue(SharedNeuro.totalInteractions() >= 6, "interactions ${SharedNeuro.totalInteractions()}")

        val candidates = listOf(
            video("x1", "Italian cooking: lasagna at home", "Kitchen"),
            video("x2", "Redstone piston door tutorial Minecraft", "Builder"),
            video("x3", "Stock market news today", "Finance"),
        )
        val ranked = SharedNeuro.rank(candidates, emptyList())
        println("NEURO ranked $ranked, queries ${SharedNeuro.discoveryQueries()}, interests ${SharedNeuro.interests()}")
        assertEquals("x2", ranked.first())
        // Saves are debounced, so write the pending one before looking.
        // Another test in the same process may have started it first, in its own folder.
        val home = SharedNeuro.directory!!
        FlowNeuroEngine.getInstance(Context(File(home))).awaitWrites()
        assertTrue(java.io.File(home).list()!!.isNotEmpty(), "nothing saved under $home")
    }

    @Test
    fun importsAnExportedBrain() = runBlocking {
        SharedNeuro.start(dir)
        (1..6).forEach { SharedNeuro.record(video("i$it", "Guitar pedal build tutorial $it", "Luthier"), SharedInteraction.WATCHED, 90f, "Building a fuzz pedal") }
        val before = SharedNeuro.totalInteractions()
        val json = SharedNeuro.exportBrain()
        // Swap in a blocked channel, as an Android backup would have.
        val blocking = json.replaceFirst("{", "{\"blockedChannels\":[\"UCBuilder\"],").replaceFirst(Regex(",\\s*\"blockedChannels\"\\s*:\\s*\\[\\s*]"), "")
        SharedNeuro.reset()
        assertEquals(0, SharedNeuro.totalInteractions())
        assertTrue(SharedNeuro.importBrain(blocking))
        assertEquals(before, SharedNeuro.totalInteractions())
        assertEquals(listOf("b1"), SharedNeuro.rank(listOf(video("b1", "Guitar pedal repair", "Builder")), emptyList()))
        // Undoing an import on a new Mac puts back a brain that has learned nothing.
        SharedNeuro.reset()
        val untrained = SharedNeuro.exportBrain()
        assertTrue(SharedNeuro.importBrain(json) && SharedNeuro.importBrain(untrained))
        assertEquals(0, SharedNeuro.totalInteractions())
        assertTrue(SharedNeuro.importBrain(json))
        assertTrue(!SharedNeuro.importBrain("not a brain"))
        assertEquals(before, SharedNeuro.totalInteractions())
    }

    @Test
    fun describesYourTaste() = runBlocking {
        SharedNeuro.start(dir)
        SharedNeuro.reset()
        assertTrue(SharedNeuro.tasteDetails(emptyList()).run { groups.isEmpty() && starterSearches.isNotEmpty() && maturity == 0f })
        (1..6).forEach { SharedNeuro.record(video("t$it", "Sourdough bread baking guide $it", "Baker"), SharedInteraction.WATCHED, 0.95f, "Sourdough starter and baking") }
        SharedNeuro.setInterest("Astronomy", true)
        val taste = SharedNeuro.tasteDetails(emptyList())
        assertTrue(taste.personaTitle.startsWith("The "), taste.personaTitle)
        assertEquals(5, taste.profile.size)
        assertEquals(5, taste.now.size)
        assertEquals(listOf("Astronomy"), taste.picks.map { it.label })
        assertTrue(taste.groups.isNotEmpty() && taste.groups.first().share == 1f && taste.groups.first().members.isNotEmpty())
        assertTrue(taste.starterSearches.isEmpty() && taste.interactions >= 6)
        assertTrue(SharedNeuro.channelSearches().isNotEmpty())
        SharedNeuro.setInterest("Astronomy", false)
    }

    private companion object {
        val shared: String = Files.createTempDirectory("neuro").toString()
    }

    @Test
    fun adoptsTheSwiftBrain() = runBlocking {
        SharedNeuro.start(dir)
        SharedNeuro.reset()
        val swift =
            """{"globalVector":{"topics":{"woodworking":0.8,"chisel":0.4},"duration":0.7,"pacing":0.3,"complexity":0.6,"isLive":0},
            "recentVector":{"topics":{"chisel":0.5},"duration":0.5,"pacing":0.5,"complexity":0.5,"isLive":0},
            "channelScores":{"UCJoiner":0.9},"totalInteractions":12,"idfWordFrequency":{"chisel":3},"idfTotalDocuments":12,
            "watchHistoryMap":{"w1":0.9},"suppressedVideoIds":["no1"],"blockedChannels":[]}"""
        assertTrue(SharedNeuro.adoptSwiftBrain(swift))
        assertEquals(12, SharedNeuro.totalInteractions())
        val once = SharedNeuro.exportBrain()
        listOf("woodwork", "chisel", "UCJoiner", "w1", "no1").forEach { assertTrue(it in once, "$it missing") }
        assertTrue(SharedNeuro.adoptSwiftBrain(swift))
        assertEquals(12, SharedNeuro.totalInteractions())
        assertTrue(!SharedNeuro.adoptSwiftBrain("not a brain"))
        assertTrue(!SharedNeuro.adoptSwiftBrain("{}"))
        SharedNeuro.reset()
    }
}
