package io.github.aedev.flow.shared

import io.github.aedev.flow.data.local.extractImportedChannelId
import io.github.aedev.flow.data.local.SearchHistoryCodec
import io.github.aedev.flow.data.local.SearchHistoryItem
import io.github.aedev.flow.data.local.TakeoutLibrarySong
import io.github.aedev.flow.data.local.TakeoutLike
import io.github.aedev.flow.data.local.TakeoutPlaylistInfo
import io.github.aedev.flow.data.local.TakeoutSearch
import io.github.aedev.flow.data.local.TakeoutWatch
import io.github.aedev.flow.data.local.YouTubeTakeoutCsvBudget
import io.github.aedev.flow.data.local.YouTubeTakeoutCsvContent
import io.github.aedev.flow.data.local.YouTubeTakeoutSubscription
import io.github.aedev.flow.data.local.isMyActivityYouTubeEntry
import io.github.aedev.flow.data.local.isTakeoutMusicPlaylist
import io.github.aedev.flow.data.local.isTakeoutWatchLater
import io.github.aedev.flow.data.local.isYouTubeTakeoutCsvEntry
import io.github.aedev.flow.data.local.isYouTubeTakeoutHtmlEntry
import io.github.aedev.flow.data.local.isYouTubeTakeoutJsonEntry
import io.github.aedev.flow.data.local.readTakeoutActivity
import io.github.aedev.flow.data.local.readTakeoutHtmlActivity
import io.github.aedev.flow.data.local.readYouTubeTakeoutCsv
import io.github.aedev.flow.data.local.resolveYouTubeTakeoutPlaylistNames
import io.github.aedev.flow.data.local.takeoutParentPath
import io.github.aedev.flow.data.local.validateYouTubeTakeoutPlaylistCount
import io.github.aedev.flow.data.local.withoutEnglishVideosSuffix
import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.recommendation.FlowNeuroEngine
import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.shared.compat.BufferedReader
import io.github.aedev.flow.shared.compat.InputStream
import io.github.aedev.flow.utils.ThumbnailUrlResolver
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Clock
import kotlin.time.Instant
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull

/** A subscribed channel found in another app's file; [avatarUrl] is empty when the file has none. */
data class SharedImportChannel(val id: String, val name: String, val avatarUrl: String)

/** A watched video; a position and duration of 0 mean the file didn't say. */
data class SharedImportWatch(
    val videoId: String,
    val title: String,
    val channelName: String,
    val channelId: String,
    val thumbnailUrl: String,
    val positionMs: Long,
    val durationMs: Long,
    val watchedAtMs: Long,
    val isMusic: Boolean,
)

data class SharedImportLike(
    val videoId: String,
    val title: String,
    val channelName: String,
    val channelId: String,
    val thumbnailUrl: String,
    val likedAtMs: Long,
    val isMusic: Boolean,
)

/** A playlist video; an empty [title] is filled in when the playlist is opened, as on Android. */
data class SharedImportVideo(val id: String, val title: String, val thumbnailUrl: String, val durationSeconds: Int)

/**
 * A playlist to create, or to add to when one with [id] is already there. [watchLater] goes to
 * Watch Later instead. A [createdAtMs] of 0 means now.
 */
data class SharedImportPlaylist(
    val id: String,
    val name: String,
    val about: String,
    val createdAtMs: Long,
    val watchLater: Boolean,
    val isMusic: Boolean,
    val videos: List<SharedImportVideo>,
)

data class SharedImportSearch(val query: String, val searchedAtMs: Long, val isMusic: Boolean)

/** Everything one import found, music included so the app can say what it left out. */
data class SharedImport(
    val channels: List<SharedImportChannel> = emptyList(),
    val watches: List<SharedImportWatch> = emptyList(),
    val likes: List<SharedImportLike> = emptyList(),
    val playlists: List<SharedImportPlaylist> = emptyList(),
    val searches: List<SharedImportSearch> = emptyList(),
    /** Videos a Takeout lists only as ads: rows an earlier import saved for them go. */
    val adVideoIds: List<String> = emptyList(),
    /** Songs saved to the YouTube Music library. */
    val librarySongs: Int = 0,
)

/** What fills in a playlist video that arrived as a bare id. */
data class SharedImportDetails(
    val title: String,
    val channelName: String,
    val channelId: String,
    val durationSeconds: Int,
    val viewCount: Long,
    val thumbnailUrl: String,
)

/** The stored search history after an import, and how many of the imported searches it kept. */
data class SharedImportedSearches(val stored: String, val kept: Int)

/** The file isn't what this import reads. */
class SharedImportException(message: String) : Exception(message)

private const val TAKEOUT_PLAYLIST_ID_PREFIX = "yt_takeout_"
private const val ENGLISH_TAKEOUT_WATCH_HISTORY = "history/watch-history.html"
private const val IMPORTED_FROM_TAKEOUT = "Imported from Google Takeout"

/** BackupRepository's limits on what imported likes and history teach FlowNeuro. */
private const val LIKES_LEARNING_DAYS = 365L
private const val MAX_LEARNED_LIKES = 500
private const val MAX_LEARNED_WATCHES = 500

private val videoIdInUrl = Regex("""[?&]v=([\w-]{10,12})""")
private val channelIdInUrl = Regex("""/channel/([^/?#]+)""")

/** Reading a large export takes a while, so it stays off the main thread. */
private suspend fun <T> offMain(work: suspend () -> T): T = withContext(Dispatchers.IO) { work() }

private fun now() = Clock.System.now().toEpochMilliseconds()

private fun thumbnail(videoId: String) = ThumbnailUrlResolver.buildHighQualityYoutubeThumbnail(videoId)

private fun stubs(ids: List<String>) = ids.map { SharedImportVideo(it, "", thumbnail(it), 0) }

/**
 * Android's imports from other apps (Settings > Backup > Import), reading files into plain
 * records. The Takeout readers are Android's own; the single-file ones follow BackupRepository
 * and WatchHistoryJson. Adding the records to the library is the app's job.
 */
object FlowImport {
    private val json = Json { ignoreUnknownKeys = true }

    /** Google Takeout's subscriptions.csv: a header, then channel id, link and name. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun youTubeSubscriptions(text: String): SharedImport = offMain { youTubeSubscriptionsNow(text) }

    private fun youTubeSubscriptionsNow(text: String): SharedImport {
        val channels =
            text.lineSequence().drop(1).mapNotNull { line ->
                val parts = line.split(",", limit = 3)
                if (parts.size < 3) return@mapNotNull null
                val id = parts[0].trim().trimStart('\uFEFF')
                val name = parts[2].trim().removeSurrounding("\"")
                if (id.isEmpty() || name.isEmpty()) null else SharedImportChannel(id, name, "")
            }.toList()
        return SharedImport(channels = channels)
    }

    /**
     * A watch history file: Takeout's HTML or JSON, or a FreeTube export. Fails on anything else,
     * or when there is nothing in it.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun watchHistory(text: String): SharedImport = offMain { watchHistoryNow(text) }

    private suspend fun watchHistoryNow(text: String): SharedImport {
        val content = text.trimStart('\uFEFF').trimStart()
        val found =
            when {
                content.startsWith("<") -> htmlHistory(text)
                content.startsWith("[") -> SharedImport(watches = takeoutJson(content))
                content.startsWith("{") -> SharedImport(watches = freeTube(content))
                else -> throw SharedImportException("invalid_format")
            }
        if (found.watches.isEmpty() && found.searches.isEmpty()) throw SharedImportException("no_entries")
        return found
    }

    private suspend fun htmlHistory(text: String): SharedImport {
        val watches = mutableListOf<TakeoutWatch>()
        val read = readTakeoutHtmlActivity(BufferedReader(text), now(), requireActivityMarkup = false) { watches += it }
        return SharedImport(
            watches = watches.map(::watch),
            searches = read.searches.map(::search),
            adVideoIds = (read.adVideoIds - watches.mapTo(HashSet()) { it.videoId }).toList(),
        )
    }

    private fun takeoutJson(text: String): List<SharedImportWatch> {
        val items =
            runCatching { json.parseToJsonElement(text) as? JsonArray }.getOrNull()
                ?: return emptyList()
        return items.filterIsInstance<JsonObject>().mapIndexedNotNull { index, item ->
            val details = item["details"]
            if (details != null && details !is kotlinx.serialization.json.JsonNull) return@mapIndexedNotNull null
            val videoId = videoIdInUrl.find(item.text("titleUrl").trim())?.groupValues?.get(1) ?: return@mapIndexedNotNull null
            val title = item.text("title").trim().removePrefix("Watched ").trim()
            if (title.isEmpty()) return@mapIndexedNotNull null
            val subtitle = (item["subtitles"] as? JsonArray)?.firstOrNull() as? JsonObject
            val time = runCatching { Instant.parse(item.text("time").trim()).toEpochMilliseconds() }.getOrNull()
            SharedImportWatch(
                videoId,
                title,
                subtitle?.text("name")?.trim().orEmpty(),
                channelIdInUrl.find(subtitle?.text("url").orEmpty())?.groupValues?.get(1).orEmpty(),
                thumbnail(videoId),
                0,
                0,
                time ?: (now() - index),
                false,
            )
        }
    }

    /** One object per line. */
    private fun freeTube(text: String): List<SharedImportWatch> =
        text.lineSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .withIndex()
            .mapNotNull { (index, line) ->
                val item = runCatching { json.parseToJsonElement(line) as? JsonObject }.getOrNull() ?: return@mapNotNull null
                val videoId = item.text("videoId").trim()
                val title = item.text("title").trim()
                if (videoId.isEmpty() || title.isEmpty()) return@mapNotNull null
                val duration = (item.number("lengthSeconds") ?: 0L).coerceAtLeast(0L) * 1000L
                val progress = ((item["watchProgress"] as? JsonPrimitive)?.doubleOrNull ?: 0.0).coerceIn(0.0, 1.0)
                val position =
                    if (duration > 0 && progress > 0) (duration * progress).toLong().coerceIn(0L, duration) else 0L
                SharedImportWatch(
                    videoId,
                    title,
                    item.text("author").trim(),
                    item.text("authorId").trim(),
                    thumbnail(videoId),
                    position,
                    duration,
                    item.number("timeWatched") ?: (now() - index),
                    false,
                )
            }.toList()

    /** Takeout's My Activity JSON, for the likes in it. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun likes(text: String): SharedImport = offMain { likesNow(text) }

    private fun likesNow(text: String): SharedImport {
        val found =
            try {
                readTakeoutActivity(InputStream(text), keepWatches = false).likes.likes
            } catch (e: IllegalArgumentException) {
                throw SharedImportException("invalid_format")
            }
        if (found.isEmpty()) throw SharedImportException("no_likes")
        return SharedImport(likes = found.map(::like))
    }

    /** Whether a file in a Takeout zip is the one the likes import reads. */
    fun isLikesEntry(name: String): Boolean = isMyActivityYouTubeEntry(name)

    /**
     * One playlist CSV from Takeout, named after its file. [watchLater] is Android's "Watch later"
     * import, which targets that list whatever the file is called.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun playlistCsv(fileName: String, text: String, watchLater: Boolean): SharedImport = offMain { playlistCsvNow(fileName, text, watchLater) }

    private fun playlistCsvNow(fileName: String, text: String, watchLater: Boolean): SharedImport {
        val name = fileName.removeSuffix(".csv").withoutEnglishVideosSuffix().trim().ifEmpty { "Imported Playlist" }
        var headerSkipped = false
        val ids =
            text.lineSequence().map { it.trim() }.filter { it.isNotEmpty() }.mapNotNull { line ->
                val wasHeader = !headerSkipped && line.startsWith("Video ID", ignoreCase = true)
                headerSkipped = true
                if (wasHeader) return@mapNotNull null
                line.trimStart('\uFEFF').split(",").first().trim()
                    .takeIf { id -> id.isNotEmpty() && id.all { it.isLetterOrDigit() || it == '_' || it == '-' } }
            }.toList()
        if (ids.isEmpty()) throw SharedImportException("no_videos")
        val toWatchLater = watchLater || isTakeoutWatchLater(fileName, name)
        val playlist =
            SharedImportPlaylist(
                if (toWatchLater) "watch_later" else "yt_import_${now()}",
                if (toWatchLater) "Watch Later" else name,
                "Imported from YouTube Takeout",
                0,
                toWatchLater,
                false,
                stubs(ids),
            )
        return SharedImport(playlists = listOf(playlist))
    }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun libreTubeSubscriptions(text: String): SharedImport = offMain { libreTubeSubscriptionsNow(text) }

    private fun libreTubeSubscriptionsNow(text: String): SharedImport {
        val items = root(text)["subscriptions"] as? JsonArray ?: JsonArray(emptyList())
        val channels =
            items.filterIsInstance<JsonObject>().mapNotNull {
                val id = it.text("channelId")
                if (id.isEmpty()) null else SharedImportChannel(id, it.text("name"), it.text("avatar"))
            }
        return SharedImport(channels = channels)
    }

    /**
     * Android's LibreTubeHistory: LibreTube lists videos oldest first and stores no date for them, so
     * they're dated a second apart, ending at [newestMs].
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun libreTubeHistory(text: String, newestMs: Long): SharedImport = offMain { libreTubeHistoryNow(text, newestMs) }

    private fun libreTubeHistoryNow(text: String, newestMs: Long): SharedImport {
        val root = root(text)
        val positions =
            (root["watchPositions"] as? JsonArray).orEmpty().filterIsInstance<JsonObject>()
                .associate { it.text("videoId") to (it.number("position") ?: 0L) }
        val watches =
            (root["watchHistory"] as? JsonArray).orEmpty().filterIsInstance<JsonObject>()
                .filter { it.text("videoId").isNotBlank() && it.text("title").isNotBlank() }
                .asReversed()
                .mapIndexed { index, watched ->
                    val id = watched.text("videoId")
                    val durationMs = (watched.number("duration") ?: 0L).coerceAtLeast(0L) * 1_000
                    val reached = (positions[id] ?: 0L).coerceAtLeast(0L)
                    SharedImportWatch(
                        id,
                        watched.text("title"),
                        watched.text("uploader"),
                        extractImportedChannelId(watched.text("uploaderUrl")),
                        watched.text("thumbnailUrl").ifBlank { thumbnail(id) },
                        if (durationMs > 0) reached.coerceAtMost(durationMs) else reached,
                        durationMs,
                        newestMs - index * 1_000L,
                        false,
                    )
                }
        if (watches.isEmpty()) throw SharedImportException("no_entries")
        return SharedImport(watches = watches)
    }

    /** LibreTube's own playlists and the Piped-style ones in the same backup. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun libreTubePlaylists(text: String): SharedImport = offMain { libreTubePlaylistsNow(text) }

    private fun libreTubePlaylistsNow(text: String): SharedImport {
        val root = root(text)
        val stamp = now()
        val playlists = mutableListOf<SharedImportPlaylist>()
        fun add(id: String, name: String, videos: List<SharedImportVideo>) {
            if (videos.isNotEmpty()) {
                playlists += SharedImportPlaylist(id, name, "Imported from LibreTube", 0, false, false, videos)
            }
        }
        (root["localPlaylists"] as? JsonArray)?.forEachIndexed { index, element ->
            val entry = element as? JsonObject ?: return@forEachIndexed
            val playlist = entry["playlist"] as? JsonObject ?: return@forEachIndexed
            val videos =
                (entry["videos"] as? JsonArray).orEmpty().filterIsInstance<JsonObject>().mapNotNull { video ->
                    val id = video.text("videoId")
                    if (id.isBlank()) return@mapNotNull null
                    SharedImportVideo(
                        id,
                        video.text("title"),
                        video.text("thumbnailUrl").ifBlank { thumbnail(id) },
                        (video.number("duration") ?: 0L).coerceAtLeast(0L).toInt(),
                    )
                }
            add("libretube_local_${index}_$stamp", playlist.text("name").ifEmpty { "Imported Playlist" }, videos)
        }
        (root["playlists"] as? JsonArray)?.forEachIndexed { index, element ->
            val entry = element as? JsonObject ?: return@forEachIndexed
            val ids = (entry["videos"] as? JsonArray).orEmpty().mapNotNull { videoId((it as? JsonPrimitive)?.contentOrNull.orEmpty()) }
            add("libretube_piped_${index}_$stamp", entry.text("name").ifEmpty { "Imported Playlist" }, stubs(ids))
        }
        if (playlists.isEmpty()) throw SharedImportException("no_content")
        return SharedImport(playlists = playlists)
    }

    private fun root(text: String): JsonObject =
        runCatching { json.parseToJsonElement(text.trimStart('\uFEFF')) as? JsonObject }.getOrNull()
            ?: throw SharedImportException("invalid_format")

    /** The video a link in a NewPipe or LibreTube file points at. */
    fun videoId(url: String): String? =
        when {
            "youtube.com/watch" in url ->
                url.substringAfter('?', "").split('&').firstOrNull { it.startsWith("v=") }?.substring(2)?.takeIf { it.isNotBlank() }
            "youtu.be/" in url ->
                url.substringAfter("youtu.be/").substringBefore("?").substringBefore("/").takeIf { it.isNotBlank() }
            else -> null
        }

    /** The channel a NewPipe uploader link points at, or empty. */
    fun channelId(url: String): String =
        when {
            "/channel/" in url -> url.substringAfter("/channel/")
            "/@" in url -> url.substringAfter("/@")
            "/user/" in url -> url.substringAfter("/user/")
            else -> ""
        }.substringBefore("/").substringBefore("?")

    fun thumbnailUrl(videoId: String): String = thumbnail(videoId)

    /** A new Takeout import; see [SharedTakeout]. */
    fun takeout(): SharedTakeout = SharedTakeout()

    /** A channel's picture, or empty when it has none or can't be looked up. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun channelAvatar(channelId: String): String =
        if (channelId.startsWith("UC")) {
            YouTube.channelLanding(channelId).getOrNull()?.header?.avatarUrl.orEmpty()
        } else {
            ""
        }

    /** A video's title and channel, or nil when YouTube doesn't give them. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun videoDetails(videoId: String): SharedImportDetails? {
        val details = YouTube.videoSummary(videoId).getOrNull()?.videoDetails ?: return null
        val title = details.title?.takeIf { it.isNotBlank() } ?: return null
        return SharedImportDetails(
            title,
            details.author.orEmpty(),
            details.channelId,
            details.lengthSeconds.toIntOrNull() ?: 0,
            details.viewCount?.toLongOrNull() ?: 0L,
            ThumbnailUrlResolver.normalizeVideoThumbnail(
                videoId,
                details.thumbnail?.thumbnails?.maxByOrNull { it.height ?: 0 }?.url,
            ),
        )
    }

    /** Seeds FlowNeuro with imported subscriptions, as Android's imports do. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun learnSubscriptions(names: List<String>) {
        val named = names.filter { it.isNotEmpty() }
        if (named.isNotEmpty()) FlowNeuroEngine.bootstrapFromSubscriptions(named)
    }

    /** Seeds FlowNeuro with the newest imported watches. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun learnHistory(watches: List<SharedImportWatch>) {
        val videos =
            watches
                .filter { !it.isMusic && it.videoId.isNotBlank() && it.title.isNotBlank() }
                .distinctBy { it.videoId }
                .sortedByDescending { it.watchedAtMs }
                .take(MAX_LEARNED_WATCHES)
                .map {
                    learned(it.videoId, it.title, it.channelName, it.channelId, it.thumbnailUrl, it.watchedAtMs, it.durationMs)
                }
        if (videos.isNotEmpty()) FlowNeuroEngine.bootstrapFromWatchHistory(videos)
    }

    /** Only likes of the past year teach, so a decade of them cannot revive abandoned topics. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun learnLikes(likes: List<SharedImportLike>) {
        val since = now() - LIKES_LEARNING_DAYS * 86_400_000L
        val videos =
            likes
                .filter { !it.isMusic && it.likedAtMs >= since }
                .take(MAX_LEARNED_LIKES)
                .map { learned(it.videoId, it.title, it.channelName, it.channelId, it.thumbnailUrl, it.likedAtMs, 0) }
        if (videos.isNotEmpty()) FlowNeuroEngine.bootstrapFromWatchHistory(videos)
    }

    private fun learned(
        id: String,
        title: String,
        channelName: String,
        channelId: String,
        thumbnailUrl: String,
        at: Long,
        durationMs: Long,
    ) = Video(
        id = id,
        title = title,
        channelName = channelName,
        channelId = channelId,
        thumbnailUrl = thumbnailUrl,
        duration = (durationMs / 1000).toInt(),
        viewCount = 0L,
        uploadDate = "",
        timestamp = at,
    )

    /**
     * Android's SearchHistoryRepository.importSearches: newest first, one entry per query, no more
     * than [maxSize], and nothing older than the auto-delete window.
     */
    fun importSearches(
        stored: String,
        searches: List<SharedImportSearch>,
        maxSize: Int,
        autoDelete: Boolean,
        retentionDays: Int,
    ): SharedImportedSearches {
        val imported = searches.filter { !it.isMusic }.map { SearchHistoryItem(query = it.query, timestamp = it.searchedAtMs) }
        val ids = imported.mapTo(HashSet()) { it.id }
        val cutoff = now() - retentionDays * 86_400_000L
        val merged =
            (SearchHistoryCodec.decode(stored) + imported)
                .filter { !autoDelete || it.timestamp >= cutoff }
                .filter { it.query.isNotBlank() }
                .sortedByDescending { it.timestamp }
                .distinctBy { it.query.trim().lowercase() }
                .take(maxSize)
        return SharedImportedSearches(SearchHistoryCodec.encode(merged), merged.count { it.id in ids })
    }

    private fun JsonObject.text(key: String): String = (this[key] as? JsonPrimitive)?.contentOrNull.orEmpty()

    private fun JsonObject.number(key: String): Long? = (this[key] as? JsonPrimitive)?.longOrNull

    private fun JsonArray?.orEmpty(): List<JsonElement> = this ?: emptyList()

    internal fun watch(watch: TakeoutWatch) =
        SharedImportWatch(
            watch.videoId,
            watch.title,
            watch.channelName,
            watch.channelId,
            thumbnail(watch.videoId),
            0,
            0,
            watch.watchedAt,
            watch.isMusic,
        )

    internal fun like(like: TakeoutLike) =
        SharedImportLike(
            like.videoId,
            like.title,
            like.channelName,
            like.channelId,
            thumbnail(like.videoId),
            like.likedAt,
            like.isMusic,
        )

    internal fun search(search: TakeoutSearch) = SharedImportSearch(search.query, search.searchedAt, search.isMusic)
}

/**
 * Android's YouTubeTakeoutImporter over the files of every archive of one export: the app hands
 * over each file it [wants], then asks for the [result].
 */
class SharedTakeout internal constructor() {
    private val budget = YouTubeTakeoutCsvBudget()
    private val subscriptions = mutableListOf<YouTubeTakeoutSubscription>()
    private val playlistsByDirectory = mutableMapOf<String, MutableList<TakeoutPlaylistInfo>>()
    private val playlistVideos = linkedMapOf<String, List<String>>()
    private val librarySongs = mutableListOf<TakeoutLibrarySong>()
    private var likes: List<TakeoutLike>? = null
    private val searches = mutableListOf<TakeoutSearch>()
    private val watches = mutableListOf<TakeoutWatch>()
    private val adVideoIds = HashSet<String>()

    fun wants(name: String): Boolean =
        name.endsWith(ENGLISH_TAKEOUT_WATCH_HISTORY, ignoreCase = true) ||
            isYouTubeTakeoutHtmlEntry(name) ||
            isYouTubeTakeoutJsonEntry(name) ||
            isMyActivityYouTubeEntry(name) ||
            isYouTubeTakeoutCsvEntry(name)

    @Throws(Throwable::class, CancellationException::class)
    suspend fun add(name: String, text: String) = offMain { addNow(name, text) }

    private suspend fun addNow(name: String, text: String) {
        val english = name.endsWith(ENGLISH_TAKEOUT_WATCH_HISTORY, ignoreCase = true)
        when {
            english || isYouTubeTakeoutHtmlEntry(name) -> {
                // Each file is stamped below the last, so two history files never share a time.
                val start = Clock.System.now().toEpochMilliseconds() - watches.size - searches.size
                val read = readTakeoutHtmlActivity(BufferedReader(text), start, requireActivityMarkup = !english) { watches += it }
                searches += read.searches
                adVideoIds += read.adVideoIds
            }

            isYouTubeTakeoutJsonEntry(name) -> {
                activity(text, keepWatches = true)?.let {
                    watches += it.watches
                    searches += it.searches
                }
            }

            // My Activity repeats the watch history, which the YouTube folder already gave.
            isMyActivityYouTubeEntry(name) -> {
                activity(text, keepWatches = false)?.let {
                    if (likes == null) likes = it.likes.likes
                    searches += it.searches
                }
            }

            isYouTubeTakeoutCsvEntry(name) -> {
                budget.startEntry()
                when (val content = readYouTubeTakeoutCsv(BufferedReader(text), budget)) {
                    is YouTubeTakeoutCsvContent.Subscriptions -> subscriptions += content.rows
                    is YouTubeTakeoutCsvContent.PlaylistVideos -> playlistVideos[name] = content.videoIds
                    is YouTubeTakeoutCsvContent.PlaylistMetadata ->
                        playlistsByDirectory.getOrPut(name.takeoutParentPath()) { mutableListOf() } += content.playlists
                    is YouTubeTakeoutCsvContent.MusicLibrarySongs -> librarySongs += content.songs
                    YouTubeTakeoutCsvContent.Unsupported -> Unit
                }
            }
        }
    }

    /** Any other JSON the archive holds is not an activity file; it is skipped, not a failed import. */
    private fun activity(text: String, keepWatches: Boolean) =
        try {
            readTakeoutActivity(InputStream(text), keepWatches = keepWatches)
        } catch (_: IllegalArgumentException) {
            null
        }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun result(): SharedImport = offMain { resultNow() }

    private fun resultNow(): SharedImport {
        val musicIds = HashSet<String>()
        watches.filter { it.isMusic }.mapTo(musicIds) { it.videoId }
        librarySongs.mapTo(musicIds) { it.videoId }
        likes.orEmpty().filter { it.isMusic }.mapTo(musicIds) { it.videoId }
        val found =
            SharedImport(
                channels = subscriptions.map { SharedImportChannel(it.channelId, it.channelName, "") },
                watches = watches.map(FlowImport::watch),
                likes = likes.orEmpty().map(FlowImport::like),
                playlists = playlists(musicIds),
                searches = searches.map(FlowImport::search),
                adVideoIds = (adVideoIds - watches.mapTo(HashSet()) { it.videoId }).toList(),
                librarySongs = librarySongs.distinctBy { it.videoId }.size,
            )
        if (found.channels.isEmpty() && found.watches.isEmpty() && found.likes.isEmpty() && found.playlists.isEmpty() &&
            found.searches.isEmpty() && found.adVideoIds.isEmpty() && found.librarySongs == 0
        ) {
            throw SharedImportException("no_content")
        }
        return found
    }

    /**
     * Each saved under its YouTube id, so importing the same export again fills the same playlist,
     * and dated when YouTube made it.
     */
    private fun playlists(musicIds: Set<String>): List<SharedImportPlaylist> {
        validateYouTubeTakeoutPlaylistCount(playlistVideos.size, playlistsByDirectory.values.sumOf { it.size })
        return playlistVideos.keys.groupBy { it.takeoutParentPath() }.flatMap { (directory, files) ->
            val infos = playlistsByDirectory[directory].orEmpty()
            val unclaimed = infos.toMutableList()
            resolveYouTubeTakeoutPlaylistNames(files, infos.map { it.title }, "Imported playlist").mapNotNull { (file, name) ->
                val info = unclaimed.firstOrNull { it.title == name }?.also { unclaimed.remove(it) }
                val ids = playlistVideos.getValue(file)
                if (ids.isEmpty()) return@mapNotNull null
                val watchLater = isTakeoutWatchLater(file, name)
                SharedImportPlaylist(
                    when {
                        watchLater -> "watch_later"
                        info != null -> TAKEOUT_PLAYLIST_ID_PREFIX + info.id
                        else -> TAKEOUT_PLAYLIST_ID_PREFIX + file.substringAfterLast('/').hashCode().toUInt()
                    },
                    if (watchLater) "Watch Later" else name,
                    IMPORTED_FROM_TAKEOUT,
                    info?.createdAt ?: 0,
                    watchLater,
                    !watchLater && isTakeoutMusicPlaylist(ids, musicIds),
                    stubs(ids),
                )
            }
        }
    }
}
