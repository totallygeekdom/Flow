package io.github.aedev.flow.data.local

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.recommendation.FeedExclusions
import io.github.aedev.flow.shared.StoredVideo
import io.github.aedev.flow.shared.compat.Context
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

// Twin of data/local/HomeFeedCacheRepository.kt: the same buckets, caps and lifetimes,
// kept in one JSON file instead of a Room table.

data class CachedHomeVideo(
    val video: Video,
    val source: String,
    val relatedSeedId: String? = null,
)

data class HomeFeedCacheFilters(
    val watchedVideoIds: Set<String> = emptySet(),
    val exclusions: FeedExclusions = FeedExclusions.NONE,
)

internal fun filterCachedHomeVideos(items: List<CachedHomeVideo>, filters: HomeFeedCacheFilters): List<CachedHomeVideo> =
    items.filter { item ->
        item.video.id !in filters.watchedVideoIds && !filters.exclusions.hidesFromRecommendations(item.video)
    }

internal fun selectReservePageFromCache(items: List<CachedHomeVideo>, maxRelated: Int = 4, maxDiscovery: Int = 4): List<CachedHomeVideo> =
    items.filter { it.source == HomeFeedCacheRepository.SOURCE_RELATED }.take(maxRelated) +
        items.filter { it.source == HomeFeedCacheRepository.SOURCE_DISCOVERY }.take(maxDiscovery)

@Serializable
private data class CacheRow(
    val bucket: String,
    val source: String,
    val seed: String?,
    val order: Int,
    val cachedAt: Long,
    val expiresAt: Long,
    val video: StoredVideo,
) {
    val key: String get() = "$bucket|$source|${seed.orEmpty()}|${video.id}"

    fun toCached() = CachedHomeVideo(video.toVideo(), source, seed)
}

class HomeFeedCacheRepository(context: Context) {
    private val file = context.filesDir.resolve("home_feed_cache.json")
    private val json = Json { ignoreUnknownKeys = true }
    private val mutex = Mutex()
    private var loaded: List<CacheRow>? = null

    private fun rows(): List<CacheRow> =
        loaded ?: (
            file.takeIf { it.exists() }
                ?.let { runCatching { json.decodeFromString<List<CacheRow>>(it.readText()) }.getOrNull() }
                .orEmpty()
        ).also { loaded = it }

    private suspend fun <T> read(now: Long, block: (List<CacheRow>) -> T): T =
        mutex.withLock { block(rows().filter { it.expiresAt > now }) }

    private suspend fun write(change: (List<CacheRow>) -> List<CacheRow>) =
        mutex.withLock {
            val updated = change(rows())
            loaded = updated
            runCatching { file.writeText(json.encodeToString(updated)) }
            Unit
        }

    /** Like Room's insert-or-replace on the cache key. */
    private fun List<CacheRow>.upsert(added: List<CacheRow>): List<CacheRow> {
        val keys = added.mapTo(HashSet()) { it.key }
        return filterNot { it.key in keys } + added
    }

    suspend fun loadLastFeed(filters: HomeFeedCacheFilters, now: Long = io.github.aedev.flow.shared.compat.System.currentTimeMillis()): List<Video> =
        loadLastFeedCards(filters, now).map { it.video }

    suspend fun loadLastFeedCards(filters: HomeFeedCacheFilters, now: Long = io.github.aedev.flow.shared.compat.System.currentTimeMillis()): List<CachedHomeVideo> =
        read(now) { rows ->
            filterCachedHomeVideos(rows.filter { it.bucket == BUCKET_LAST_FEED }.sortedBy { it.order }.map { it.toCached() }, filters)
        }

    suspend fun saveLastFeed(
        videos: List<Video>,
        laneOf: (String) -> String? = { null },
        foundByOf: (String) -> String? = { null },
        now: Long = io.github.aedev.flow.shared.compat.System.currentTimeMillis(),
    ) = write { rows ->
        rows.filterNot { it.bucket == BUCKET_LAST_FEED } +
            videos.take(LAST_FEED_CAP).mapIndexed { index, video ->
                CacheRow(BUCKET_LAST_FEED, laneOf(video.id) ?: SOURCE_LAST_FEED, foundByOf(video.id), index, now, now + LAST_FEED_TTL_MS, StoredVideo.of(video))
            }
    }

    /** The Shorts feed's unserved reels: one bucket, replaced whole on every save. */
    suspend fun saveShortsReserve(items: List<CachedHomeVideo>, now: Long = io.github.aedev.flow.shared.compat.System.currentTimeMillis()) {
        val added =
            items.distinctBy { it.video.id }.take(SHORTS_RESERVE_CAP).mapIndexed { index, item ->
                CacheRow(BUCKET_SHORTS_RESERVE, item.source, item.relatedSeedId, index, now, now + SHORTS_RESERVE_TTL_MS, StoredVideo.of(item.video))
            }
        write { rows -> rows.filterNot { it.bucket == BUCKET_SHORTS_RESERVE } + added }
    }

    suspend fun loadShortsReserve(filters: HomeFeedCacheFilters, now: Long = io.github.aedev.flow.shared.compat.System.currentTimeMillis()): List<CachedHomeVideo> =
        read(now) { rows ->
            filterCachedHomeVideos(rows.filter { it.bucket == BUCKET_SHORTS_RESERVE }.sortedBy { it.order }.map { it.toCached() }, filters)
        }

    suspend fun loadReservePage(
        filters: HomeFeedCacheFilters,
        now: Long = io.github.aedev.flow.shared.compat.System.currentTimeMillis(),
        maxRelated: Int = 4,
        maxDiscovery: Int = 4,
    ): List<CachedHomeVideo> =
        read(now) { rows ->
            val reserve =
                rows.filter { it.bucket == BUCKET_RESERVE }
                    .sortedWith(compareByDescending<CacheRow> { it.cachedAt }.thenBy { it.order })
                    .take(RESERVE_CAP)
                    .map { it.toCached() }
            selectReservePageFromCache(filterCachedHomeVideos(reserve, filters), maxRelated, maxDiscovery)
        }

    suspend fun saveReserve(items: List<CachedHomeVideo>, now: Long = io.github.aedev.flow.shared.compat.System.currentTimeMillis()) {
        if (items.isEmpty()) return
        write { rows ->
            val added =
                items.distinctBy { it.video.id }.take(RESERVE_CAP).mapIndexed { index, item ->
                    CacheRow(BUCKET_RESERVE, item.source, item.relatedSeedId, index, now, now + RESERVE_TTL_MS, StoredVideo.of(item.video))
                }
            val all = rows.upsert(added)
            val kept =
                all.filter { it.bucket == BUCKET_RESERVE }
                    .sortedWith(compareByDescending<CacheRow> { it.cachedAt }.thenBy { it.order })
                    .take(RESERVE_CAP)
            all.filterNot { it.bucket == BUCKET_RESERVE } + kept
        }
    }

    suspend fun loadRelated(seedId: String, filters: HomeFeedCacheFilters, now: Long = io.github.aedev.flow.shared.compat.System.currentTimeMillis()): List<Video> =
        read(now) { rows ->
            val related = rows.filter { it.bucket == BUCKET_RELATED && it.seed == seedId }.sortedBy { it.order }.map { it.toCached() }
            filterCachedHomeVideos(related, filters).map { it.video }
        }

    suspend fun saveRelated(seedId: String, videos: List<Video>, now: Long = io.github.aedev.flow.shared.compat.System.currentTimeMillis()) {
        if (seedId.isBlank() || videos.isEmpty()) return
        write { rows ->
            val all =
                rows.filterNot { it.bucket == BUCKET_RELATED && it.seed == seedId } +
                    videos.take(RELATED_PER_SEED_CAP).mapIndexed { index, video ->
                        CacheRow(BUCKET_RELATED, SOURCE_RELATED, seedId, index, now, now + RELATED_TTL_MS, StoredVideo.of(video))
                    }
            // Only the seeds asked most recently are kept.
            val seeds =
                all.filter { it.bucket == BUCKET_RELATED }
                    .sortedByDescending { it.cachedAt }
                    .map { it.seed }
                    .distinct()
                    .take(RELATED_SEED_CAP)
                    .toHashSet()
            all.filter { it.expiresAt > now && (it.bucket != BUCKET_RELATED || it.seed in seeds) }
        }
    }

    suspend fun loadVideoMetadata(
        ids: Collection<String>,
        now: Long = io.github.aedev.flow.shared.compat.System.currentTimeMillis(),
    ): Map<String, Video> {
        if (ids.isEmpty()) return emptyMap()
        val wanted = ids.toHashSet()
        return read(now) { rows ->
            rows.filter { it.bucket == BUCKET_VIDEO_META && it.expiresAt > now && it.video.id in wanted }
                .associate { it.video.id to it.video.toVideo() }
        }
    }

    suspend fun saveVideoMetadata(videos: List<Video>, now: Long = io.github.aedev.flow.shared.compat.System.currentTimeMillis()) {
        if (videos.isEmpty()) return
        write { rows ->
            val added =
                videos.distinctBy { it.id }.map {
                    CacheRow(BUCKET_VIDEO_META, BUCKET_VIDEO_META, null, 0, now, now + VIDEO_META_TTL_MS, StoredVideo.of(it))
                }
            val all = rows.upsert(added)
            val kept = all.filter { it.bucket == BUCKET_VIDEO_META }.sortedByDescending { it.cachedAt }.take(VIDEO_META_CAP)
            all.filterNot { it.bucket == BUCKET_VIDEO_META } + kept
        }
    }

    suspend fun deleteVideo(videoId: String) {
        if (videoId.isNotBlank()) write { rows -> rows.filterNot { it.video.id == videoId } }
    }

    suspend fun consumeReserve(videoIds: Collection<String>) {
        if (videoIds.isEmpty()) return
        val ids = videoIds.toHashSet()
        write { rows -> rows.filterNot { it.bucket == BUCKET_RESERVE && it.video.id in ids } }
    }

    suspend fun deleteChannel(channelId: String) {
        if (channelId.isNotBlank()) write { rows -> rows.filterNot { it.video.channelId == channelId } }
    }

    suspend fun clearAll() = write { emptyList() }

    companion object {
        private val open = HashMap<String, HomeFeedCacheRepository>()

        /** One instance per folder: Home and Shorts share the file, so they must share its rows. */
        fun of(context: Context): HomeFeedCacheRepository = open.getOrPut(context.filesDir.toString()) { HomeFeedCacheRepository(context) }

        const val SOURCE_SUBS = "SUBS"
        const val SOURCE_RELATED = "RELATED"
        const val SOURCE_DISCOVERY = "DISCOVERY"
        const val SOURCE_LAST_FEED = "LAST_FEED"

        private const val BUCKET_LAST_FEED = "LAST_FEED"
        private const val BUCKET_SHORTS_RESERVE = "SHORTS_RESERVE"
        private const val SHORTS_RESERVE_CAP = 120
        private const val SHORTS_RESERVE_TTL_MS = 12L * 60L * 60L * 1000L
        private const val BUCKET_RESERVE = "RESERVE"
        private const val BUCKET_RELATED = "RELATED"
        private const val BUCKET_VIDEO_META = "VIDEO_META"
        private const val VIDEO_META_CAP = 600
        private const val VIDEO_META_TTL_MS = 7L * 24L * 60L * 60L * 1000L

        private const val LAST_FEED_CAP = 60
        private const val RESERVE_CAP = 200
        private const val RELATED_PER_SEED_CAP = 20
        private const val RELATED_SEED_CAP = 50

        private const val LAST_FEED_TTL_MS = 8L * 60L * 60L * 1000L
        private const val RESERVE_TTL_MS = 12L * 60L * 60L * 1000L
        private const val RELATED_TTL_MS = 90L * 60L * 1000L
    }
}
