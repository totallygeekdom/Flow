package probe

import io.github.aedev.flow.shared.FlowYouTube
import kotlin.test.Test
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.toKString
import kotlinx.coroutines.runBlocking
import platform.posix.getenv

/**
 * The playlist probe on the Mac's native build, through the same facade the app calls, to
 * compare with the JVM probe. Skipped unless PROBE_PLAYLIST is set:
 *
 *     PROBE_PLAYLIST=PL... ./gradlew -p mac/SharedCore macosArm64Test -i
 */
class NativePlaylistProbe {
    @OptIn(ExperimentalForeignApi::class)
    @Test
    fun playlist() = runBlocking {
        val id = getenv("PROBE_PLAYLIST")?.toKString() ?: return@runBlocking
        val first = FlowYouTube.playlist(id, null)
        println("PROBE native page 1: ${first.videos.size} videos, count ${first.videoCount}, token ${first.continuation?.take(16)}")
        var token = first.continuation
        var page = 2
        while (token != null && page < 6) {
            val next =
                try {
                    FlowYouTube.playlist(id, token)
                } catch (error: Throwable) {
                    println("PROBE native page $page failed: $error")
                    error.printStackTrace()
                    break
                }
            println("PROBE native page $page: ${next.videos.size} videos, token ${next.continuation?.take(16)}")
            token = next.continuation
            page++
        }
    }
}
