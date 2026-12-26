package facade

import io.github.aedev.flow.innertube.models.response.PlayerResponse
import io.github.aedev.flow.shared.sharedPlayer
import kotlinx.serialization.json.Json
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class SharedPlayerTests {
    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false }

    private fun read(text: String) = sharedPlayer(json.decodeFromString<PlayerResponse>(text))

    @Test
    fun refusalCarriesYouTubesReason() {
        val player = read("""{"responseContext":{},"playabilityStatus":{"status":"LOGIN_REQUIRED","reason":"Sign in to confirm your age"}}""")
        assertEquals("Sign in to confirm your age", player.refusal)
    }

    @Test
    fun skipsCipheredAndFlattenedAudio() {
        fun format(itag: Int, mime: String, extra: String) =
            """{"itag":$itag,"mimeType":"$mime","quality":"q","bitrate":100$extra}"""
        val formats =
            listOf(
                format(137, "video/mp4", ""","url":"https://v/137","width":1920,"height":1080"""),
                format(140, "audio/mp4", ""","url":"https://v/140""""),
                format(140, "audio/mp4", ""","url":"https://v/140drc","isDrc":true"""),
                format(251, "audio/webm", ""","signatureCipher":"s""""),
            ).joinToString(",")
        val player =
            read(
                """{"responseContext":{},"playabilityStatus":{"status":"OK"},
                "videoDetails":{"videoId":"abc","title":"T","author":"A","channelId":"UC1","lengthSeconds":"300","viewCount":"42"},
                "streamingData":{"adaptiveFormats":[$formats]}}""",
            )
        assertNull(player.refusal)
        assertEquals(300, player.lengthSeconds)
        // The DRC copy rides along, marked, for "Stable volume" to pick.
        assertEquals(listOf("https://v/137", "https://v/140", "https://v/140drc"), player.adaptiveFormats.map { it.url })
        assertEquals(listOf(false, false, true), player.adaptiveFormats.map { it.isStableVolume })
    }
}
