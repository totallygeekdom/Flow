package io.github.aedev.flow.shared

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.model.VideoCollaborator
import kotlinx.serialization.Serializable

/** A card as Home's Mac-side stores keep it (Android keeps the same fields in Room). */
@Serializable
internal data class StoredVideo(
    val id: String,
    val title: String,
    val channelName: String,
    val channelId: String,
    val thumbnailUrl: String,
    val duration: Int,
    val viewCount: Long,
    val uploadDate: String,
    val timestamp: Long,
    val channelThumbnailUrl: String = "",
    val channelThumbnailUrls: List<String> = emptyList(),
    val tags: List<String> = emptyList(),
    val isLive: Boolean = false,
    val isShort: Boolean = false,
    val isUpcoming: Boolean = false,
    val isMusic: Boolean = false,
    val collaborators: List<VideoCollaborator> = emptyList(),
) {
    fun toVideo() =
        Video(
            id = id,
            title = title,
            channelName = channelName,
            channelId = channelId,
            thumbnailUrl = thumbnailUrl,
            duration = duration,
            viewCount = viewCount,
            uploadDate = uploadDate,
            timestamp = timestamp,
            channelThumbnailUrl = channelThumbnailUrl,
            channelThumbnailUrls = channelThumbnailUrls,
            tags = tags,
            isLive = isLive,
            isShort = isShort,
            isUpcoming = isUpcoming,
            isMusic = isMusic,
            collaborators = collaborators,
        )

    companion object {
        fun of(video: Video) =
            StoredVideo(
                video.id, video.title, video.channelName, video.channelId, video.thumbnailUrl, video.duration,
                video.viewCount, video.uploadDate, video.timestamp, video.channelThumbnailUrl,
                video.channelThumbnailUrls, video.tags, video.isLive, video.isShort, video.isUpcoming,
                video.isMusic, video.collaborators,
            )
    }
}
