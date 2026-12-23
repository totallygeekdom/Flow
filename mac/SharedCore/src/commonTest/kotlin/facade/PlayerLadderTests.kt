package facade

import io.github.aedev.flow.innertube.models.YouTubeClient
import io.github.aedev.flow.innertube.models.response.PlayerResponse
import io.github.aedev.flow.shared.ClientGates
import io.github.aedev.flow.shared.walkLadder
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

class PlayerLadderTests {
    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false }

    private fun response(text: String) = json.decodeFromString<PlayerResponse>(text)

    private val refused =
        response("""{"responseContext":{},"playabilityStatus":{"status":"UNPLAYABLE","reason":"Not on this app"}}""")

    private val playable =
        response(
            """{"responseContext":{},"playabilityStatus":{"status":"OK"},"streamingData":{"adaptiveFormats":[
            {"itag":137,"url":"https://v/137","mimeType":"video/mp4; codecs=\"avc1.6\"","quality":"q","width":1920,"height":1080},
            {"itag":140,"url":"https://v/140","mimeType":"audio/mp4; codecs=\"mp4a.40.2\"","quality":"q"}]}}""",
        )

    @Test
    fun asksAndroidVrWhenVisionOsRefuses() =
        runTest {
            val asked = mutableListOf<YouTubeClient>()
            val outcome =
                walkLadder(ClientGates()) { client ->
                    asked += client
                    if (client == YouTubeClient.VISIONOS) refused else playable
                }
            assertEquals(listOf(YouTubeClient.VISIONOS, YouTubeClient.ANDROID_VR_1_65_10), asked)
            assertEquals(YouTubeClient.ANDROID_VR_1_65_10.userAgent, outcome.player?.userAgent)
        }

    @Test
    fun keepsTheFirstReasonWhenAllRefuse() =
        runTest {
            val outcome = walkLadder(ClientGates()) { refused }
            assertNull(outcome.player)
            assertEquals("Not on this app", outcome.refusal?.refusal)
            // VISIONOS, the four ANDROID_VR builds, ANDROID, then the two extra last resorts.
            assertEquals(8, outcome.reasons.size)
        }

    @Test
    fun aClientRefusedInPlaybackIsAskedLast() =
        runTest {
            val gates = ClientGates()
            gates.reportDenied("https://r.example/v?expire=9999999999&c=VISIONOS")
            val asked = mutableListOf<YouTubeClient>()
            walkLadder(gates) { client ->
                asked += client
                playable
            }
            assertEquals(YouTubeClient.ANDROID_VR_1_65_10, asked.first())
            // With nothing else left, it is tried again rather than giving up.
            val outcome = walkLadder(gates) { if (it == YouTubeClient.VISIONOS) playable else refused }
            assertNotNull(outcome.player)
        }

    @Test
    fun anExpiredLinkIsNotTheClientsFault() {
        val gates = ClientGates()
        gates.reportDenied("https://r.example/v?expire=1&c=VISIONOS")
        assertEquals(false, gates.isGated(YouTubeClient.VISIONOS))
    }
}
