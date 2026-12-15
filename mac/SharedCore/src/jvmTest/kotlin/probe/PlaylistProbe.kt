package probe

import io.github.aedev.flow.innertube.InnerTube
import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.innertube.models.YouTubeClient
import io.ktor.client.statement.bodyAsText
import kotlin.test.Test
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/**
 * Live diagnosis, skipped unless PROBE_PLAYLIST names a playlist id. Prints where the first
 * page's continuation items sit, and what the shared engine's parser makes of each page:
 *
 *     PROBE_PLAYLIST=PL... ./gradlew -p mac/SharedCore jvmTest --tests probe.PlaylistProbe -i
 */
class PlaylistProbe {
    @Test
    fun playlist() = runBlocking {
        val id = System.getenv("PROBE_PLAYLIST") ?: return@runBlocking
        val client = YouTube.liveWebClient(YouTubeClient.WEB)
        println("PROBE client ${client.clientName} ${client.clientVersion}")
        val raw = InnerTube().channelBrowse(client, channelId = "VL$id").bodyAsText()
        val json = Json.parseToJsonElement(raw)
        walk(json, "")
        val first = YouTube.videoPlaylistPage(id).getOrThrow()
        println("PROBE page 1: ${first.videos.size} videos, count ${first.videoCount}, grid ${first.isShortsGrid}, token ${first.continuation?.take(16)}")
        var token = first.continuation
        var page = 2
        while (token != null && page < 6) {
            val next = YouTube.videoPlaylistPage(id, token).getOrThrow()
            println("PROBE page $page: ${next.videos.size} videos, token ${next.continuation?.take(16)}")
            token = next.continuation
            page++
        }
    }

    /** Every list that holds video lockups or a continuation item, with its path and size. */
    private fun walk(node: JsonElement, path: String) {
        when (node) {
            is JsonArray -> {
                val lockups = node.count { (it as? JsonObject)?.containsKey("lockupViewModel") == true || (it as? JsonObject)?.containsKey("playlistVideoRenderer") == true }
                val continuations = node.indices.filter { i -> (node[i] as? JsonObject)?.keys?.any { it.startsWith("continuationItem") } == true }
                if (lockups > 0 || continuations.isNotEmpty()) println("PROBE list $path size ${node.size}, videos $lockups, continuation items at $continuations")
                node.forEachIndexed { i, child -> walk(child, "$path[$i]") }
            }
            is JsonObject -> node.forEach { (key, child) -> walk(child, "$path.$key") }
            else -> Unit
        }
    }
}
