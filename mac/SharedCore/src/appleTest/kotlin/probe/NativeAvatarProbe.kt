package probe

import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.shared.FlowYouTube
import io.github.aedev.flow.shared.SharedChannelTab
import io.github.aedev.flow.shared.SharedVideo
import kotlin.test.Test
import kotlin.time.TimeSource
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.toKString
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import platform.AppKit.NSImage
import platform.Foundation.NSData
import platform.Foundation.NSURL
import platform.Foundation.dataWithContentsOfURL
import platform.posix.getenv

/**
 * Where channel pictures get lost: which lists carry an address, what the per-channel lookup
 * answers, and whether the picture itself loads. Skipped unless PROBE_AVATARS is set to a search:
 *
 *     PROBE_AVATARS="space documentary" ./gradlew -p mac/SharedCore macosArm64Test --rerun -i | grep PROBE
 */
class NativeAvatarProbe {
    @OptIn(ExperimentalForeignApi::class)
    @Test
    fun avatars() = runBlocking {
        val query = getenv("PROBE_AVATARS")?.toKString() ?: return@runBlocking
        val search = attempt("search") { FlowYouTube.searchVideos(query, null, null).videos }.orEmpty()
        report("search", search)
        val seed = search.firstOrNull { !it.isShort } ?: return@runBlocking
        val related = attempt("related") { FlowYouTube.watchNext(seed.id).related }.orEmpty()
        report("related", related)
        report("channel", attempt("channel") { FlowYouTube.channelTab(seed.channelId, seed.channelName, SharedChannelTab.VIDEOS, null).videos }.orEmpty())
        val short = attempt("shorts feed") { FlowYouTube.shortsFeed(null).videos }.orEmpty().firstOrNull()
        report("short", listOfNotNull(short?.let { attempt("short details") { FlowYouTube.shortDetails(it.id)?.video } }))

        val channels = (related + search).filter { it.channelId.isNotBlank() }.distinctBy { it.channelId }.take(24)
        // One landing request with its error showing: channelTab hides a failed landing as "no picture".
        attempt("landing") { YouTube.channelLanding(channels.first().channelId).getOrThrow().header?.avatarUrl }
            .let { println("PROBE landing alone: '$it'") }
        // The app's lookup as it is now: every card on screen at once, landing plus videos tab each.
        val start = TimeSource.Monotonic.markNow()
        channels
            .map { video ->
                async {
                    val url = attempt("lookup ${video.channelId}") { FlowYouTube.channelTab(video.channelId, video.channelName, SharedChannelTab.VIDEOS, null).avatarUrl }
                    println("PROBE lookup ${video.channelId} after ${start.elapsedNow().inWholeMilliseconds} ms: '$url'")
                    url
                }
            }.awaitAll()
            .let { urls -> println("PROBE lookups: ${urls.count { !it.isNullOrBlank() }} of ${urls.size} gave an address") }
    }

    private fun report(list: String, videos: List<SharedVideo>) {
        val urls = videos.map { it.channelThumbnailUrl }.filter(String::isNotBlank)
        println("PROBE $list: ${urls.size} of ${videos.size} have an address, ${videos.count { it.channelId.isBlank() }} have no channel id")
        urls.firstOrNull()?.let { println("PROBE $list picture: $it -> ${load(it)}") }
    }

    private fun load(address: String): String {
        val url = NSURL.URLWithString(address) ?: return "not a URL"
        val data = NSData.dataWithContentsOfURL(url) ?: return "download failed"
        return if (NSImage(data = data).valid) "${data.length} bytes, a valid image" else "${data.length} bytes, not an image"
    }

    private suspend fun <T> attempt(what: String, work: suspend () -> T): T? =
        try {
            work()
        } catch (error: Throwable) {
            println("PROBE $what failed: $error")
            null
        }
}
