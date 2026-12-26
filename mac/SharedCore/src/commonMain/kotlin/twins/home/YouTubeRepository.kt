package io.github.aedev.flow.data.repository

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.model.VideoCollaborator
import io.github.aedev.flow.data.model.needsCollaboratorResolution
import io.github.aedev.flow.innertube.YouTube
import io.github.aedev.flow.innertube.models.response.WatchMetadataResponse
import io.github.aedev.flow.innertube.pages.YouTubeCountParser
import io.github.aedev.flow.innertube.pages.parseYouTubeViewCount
import io.github.aedev.flow.innertube.pages.search.resultVideos
import io.github.aedev.flow.shared.compat.LruCache
import io.github.aedev.flow.utils.ThumbnailUrlResolver
import io.github.aedev.flow.utils.avatarImageIdentityKey
import io.github.aedev.flow.utils.relativedate.RelativeUploadDateParser
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.supervisorScope
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json

/**
 * Twin of the parts of YouTubeRepository that Home calls: search pages, a seed's related list,
 * and filling in channel pictures and collaborators. Mirrors upstream's code.
 */
class YouTubeRepository {
    private val avatarStacks = LruCache<String, List<String>>(300)
    private val collaboratorCache = LruCache<String, List<VideoCollaborator>>(300)
    private val channelCache = LruCache<String, ChannelDetails>(300)

    private data class ChannelDetails(val channelId: String, val channelName: String, val avatarUrl: String)

    suspend fun searchVideoPage(query: String, continuation: String? = null): Result<Pair<List<Video>, String?>> =
        YouTube.videoSearch(query, continuation = continuation).map { page -> page.resultVideos() to page.continuation }

    suspend fun searchVideos(query: String, params: String? = null): Pair<List<Video>, String?> =
        YouTube.videoSearch(query, params = params)
            .map { page -> page.resultVideos() to page.continuation }
            .getOrElse { emptyList<Video>() to null }

    /** Mirrors upstream's mergeWatchMetadata. */
    suspend fun refreshVideoMetadata(video: Video): Video? {
        val response = watchMetadata(video.id) ?: return null
        val uploadDate = response.uploadDate()?.takeIf { it.isNotBlank() } ?: return null
        val hl = YouTube.locale.hl
        val timestamp =
            video.timestamp.takeIf { video.timestampIsExact }
                ?: response.relativeUploadDate()?.let { RelativeUploadDateParser.parse(it, hl) }
                // Android also reads absolute dates here; its date parser needs java.time.
                ?: video.timestamp
        val avatarUrl = response.channelAvatarUrl().orEmpty().ifBlank { video.channelThumbnailUrl }
        val channelId = response.channelId().orEmpty().ifBlank { video.channelId }
        return video.copy(
            title = response.title().orEmpty().ifBlank { video.title },
            channelName = response.channelName().orEmpty().ifBlank { video.channelName },
            channelId = channelId,
            channelHandle = response.channelHandle() ?: video.channelHandle.takeIf { channelId == video.channelId },
            viewCount = YouTubeCountParser.parse(response.viewCountText(), hl) ?: video.viewCount,
            likeCount = YouTubeCountParser.parse(response.likeCountText(), hl) ?: video.likeCount,
            uploadDate = uploadDate,
            timestamp = timestamp,
            description = response.description().orEmpty().ifBlank { video.description },
            channelThumbnailUrl = avatarUrl,
            channelThumbnailUrls =
                if (avatarUrl.isNotBlank()) (listOf(avatarUrl) + video.channelThumbnailUrls).distinct()
                else video.channelThumbnailUrls,
        )
    }

    suspend fun getRelatedCandidates(videoId: String, forFeed: Boolean = false): List<Video> {
        val response = watchMetadata(videoId) ?: return emptyList()
        return enrichLikelyCollabAvatarStacks(relatedVideos(response))
            .filter { it.id.isNotBlank() && it.id != videoId }
            .distinctBy { it.id }
    }

    private suspend fun watchMetadata(videoId: String): WatchMetadataResponse? {
        val raw = YouTube.watchNextJson(videoId).getOrNull() ?: return null
        return runCatching { watchJson.decodeFromJsonElement(WatchMetadataResponse.serializer(), raw) }.getOrNull()
    }

    private fun relatedVideos(response: WatchMetadataResponse): List<Video> =
        response.relatedVideos(YouTube.locale.hl).mapNotNull { cv ->
            val id = cv.videoId ?: return@mapNotNull null
            val uploadDateText = cv.publishedTimeText?.text().orEmpty()
            Video(
                id = id,
                title = cv.title?.text().orEmpty(),
                channelName = cv.longBylineText?.text().orEmpty(),
                channelId = cv.channelId().orEmpty(),
                thumbnailUrl =
                    cv.thumbnail?.bestUrl()?.let { ThumbnailUrlResolver.normalizeVideoThumbnail(id, it) }
                        ?: ThumbnailUrlResolver.buildHighQualityYoutubeThumbnail(id),
                channelThumbnailUrl = cv.channelAvatarUrl?.let(ThumbnailUrlResolver::resolveChannelAvatar).orEmpty(),
                channelThumbnailUrls = cv.collaborators.map { it.thumbnailUrl }.filter { it.isNotBlank() },
                collaborators = cv.collaborators,
                duration = if (cv.isLive) 0 else durationSeconds(cv.lengthText?.text()),
                viewCount = parseYouTubeViewCount(cv.viewCountText?.text()),
                uploadDate = uploadDateText,
                timestamp = RelativeUploadDateParser.parse(uploadDateText, YouTube.locale.hl) ?: 0L,
                isLive = cv.isLive,
                isShort = cv.isShort,
                membersOnlyText = cv.membersOnlyText,
                channelHandle = cv.channelHandle,
            )
        }

    private fun durationSeconds(text: String?): Int {
        if (text.isNullOrBlank()) return 0
        val parts = text.split(":").mapNotNull { it.trim().toIntOrNull() }
        return when (parts.size) {
            3 -> parts[0] * 3600 + parts[1] * 60 + parts[2]
            2 -> parts[0] * 60 + parts[1]
            1 -> parts[0]
            else -> 0
        }
    }

    suspend fun enrichLikelyCollabAvatarStacks(videos: List<Video>, limit: Int = 10): List<Video> =
        supervisorScope {
            val candidates = videos.filter { it.needsCollaboratorResolution() }.take(limit)
            if (candidates.isEmpty()) return@supervisorScope videos
            val fetched =
                candidates.chunked(3).flatMap { batch ->
                    batch.map { video ->
                        async {
                            val cachedCollaborators = collaboratorCache[video.id]
                            val cachedStack = avatarStacks[video.id]
                            val (collaborators, fetchedStack) =
                                if (cachedCollaborators != null || cachedStack != null) {
                                    cachedCollaborators.orEmpty() to cachedStack.orEmpty()
                                } else {
                                    withTimeoutOrNull(4_000L) { YouTube.videoOwnerCredits(video.id).getOrNull() }
                                        ?.also { (items, urls) ->
                                            if (items.isNotEmpty()) collaboratorCache.put(video.id, items)
                                            avatarStacks.put(video.id, urls)
                                        } ?: (emptyList<VideoCollaborator>() to emptyList())
                                }
                            val stack = collaborators.map { it.thumbnailUrl }.filter { it.isNotBlank() }.ifEmpty { fetchedStack }
                            video.id to (collaborators to stack)
                        }
                    }.awaitAll()
                }.filter { (_, result) -> result.first.size > 1 || result.second.size > 1 }.toMap()
            if (fetched.isEmpty()) return@supervisorScope videos
            videos.map { video ->
                val (collaborators, stack) = fetched[video.id] ?: return@map video
                val merged =
                    (stack + video.channelThumbnailUrls + video.channelThumbnailUrl)
                        .map { it.trim() }
                        .filter { it.isNotEmpty() }
                        .distinctBy { it.avatarImageIdentityKey() }
                        .take(3)
                if (merged.size > 1 || collaborators.size > 1) {
                    video.copy(
                        channelId = video.channelId.ifBlank { collaborators.firstOrNull()?.channelId.orEmpty() },
                        channelName =
                            collaborators.map { it.name }.filter { it.isNotBlank() }.takeIf { it.size > 1 }?.joinToString(" and ")
                                ?: video.channelName,
                        channelThumbnailUrl = merged.firstOrNull() ?: video.channelThumbnailUrl,
                        channelThumbnailUrls = merged.ifEmpty { video.channelThumbnailUrls },
                        collaborators = collaborators.ifEmpty { video.collaborators },
                    )
                } else {
                    video
                }
            }
        }

    suspend fun enrichMissingChannelMetadata(videos: List<Video>, limit: Int = 10): List<Video> =
        supervisorScope {
            val candidates = videos.filter { it.id.isNotBlank() && it.needsChannelMetadata() }.take(limit)
            if (candidates.isEmpty()) return@supervisorScope videos
            val gate = Semaphore(4)
            val byVideo =
                candidates.map { video -> async { gate.withPermit { video.id to channelDetails(video) } } }
                    .awaitAll()
                    .mapNotNull { (id, details) -> details?.let { id to it } }
                    .toMap()
            if (byVideo.isEmpty()) return@supervisorScope videos
            videos.map { video ->
                val details = byVideo[video.id] ?: return@map video
                val avatarUrl = details.avatarUrl.ifBlank { video.channelThumbnailUrl }
                video.copy(
                    channelId = details.channelId.ifBlank { video.channelId },
                    channelName = details.channelName.ifBlank { video.channelName },
                    channelThumbnailUrl = avatarUrl,
                    channelThumbnailUrls =
                        if (avatarUrl.isNotBlank()) (listOf(avatarUrl) + video.channelThumbnailUrls).distinct()
                        else video.channelThumbnailUrls,
                )
            }
        }

    private suspend fun channelDetails(video: Video): ChannelDetails? {
        channelCache[video.id]?.let { return it }
        val fromChannel =
            video.channelId.takeIf { it.startsWith("UC") }?.let { channelId ->
                withTimeoutOrNull(6_000L) {
                    YouTube.channelLanding(channelId).getOrNull()?.header?.let { ChannelDetails(it.id, it.title, it.avatarUrl) }
                }
            }
        val details =
            fromChannel?.takeIf { it.avatarUrl.isNotBlank() }
                ?: withTimeoutOrNull(5_000L) { watchMetadata(video.id) }?.let { response ->
                    ChannelDetails(
                        channelId = response.channelId().orEmpty(),
                        channelName = response.channelName().orEmpty(),
                        avatarUrl = response.channelAvatarUrl().orEmpty(),
                    )
                }
                ?: fromChannel
        if (details != null && details.channelId.isNotBlank() && details.avatarUrl.isNotBlank()) channelCache.put(video.id, details)
        return details
    }

    private companion object {
        val watchJson = Json { ignoreUnknownKeys = true }
    }
}

/** No real channel id, or no avatar that can be shown (blank, a video frame or a channel page URL). */
internal fun Video.needsChannelMetadata(): Boolean =
    channelId.isBlank() ||
        !channelId.startsWith("UC") ||
        channelThumbnailUrl.isBlank() ||
        ThumbnailUrlResolver.isUnusableChannelAvatar(channelThumbnailUrl)
