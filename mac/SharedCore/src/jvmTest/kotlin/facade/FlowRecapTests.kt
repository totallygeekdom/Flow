package facade

import io.github.aedev.flow.shared.FlowRecap
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking

class FlowRecapTests {
    @Test
    fun aWatchedVideoLandsInThisMonth() = runBlocking {
        FlowRecap.start(Files.createTempDirectory("recap").toString(), emptyMap())
        fun at(position: Long) =
            FlowRecap.progress("vid", "Title", "Chan", "chan", "", false, false, position, 100_000)
        at(0)
        delay(50)
        at(30_000)
        FlowRecap.finish()
        FlowRecap.action("LIKE")
        delay(500)

        val month = FlowRecap.months().single()
        val recap = FlowRecap.summary(month)!!
        assertEquals(1, recap.views)
        assertEquals(1, recap.likes)
        assertEquals("Title", recap.topVideos.single().name)
        assertEquals(1, recap.discoveredChannels.size)
        assertEquals(1, FlowRecap.summary("")!!.views)
        assertEquals("Intro", recap.story.first())
        assertEquals("Summary", recap.story.last())
        // One view is too little to be offered as a recap.
        assertEquals(null, FlowRecap.readyPeriod())

        // What a master backup carries, and putting it back.
        val saved = FlowRecap.backupJson()!!
        FlowRecap.clearBackup()
        assertEquals(emptyList(), FlowRecap.months())
        assertEquals(null, FlowRecap.backupJson())
        assertEquals(false, FlowRecap.restoreBackup("""{"version":1,"music":{}}"""))
        assertEquals(true, FlowRecap.restoreBackup(saved))
        assertEquals(1, FlowRecap.summary(month)!!.views)
        FlowRecap.flush()
    }
}
