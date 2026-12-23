package io.github.aedev.flow.shared

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.playlist.PlaylistFileCodec
import io.github.aedev.flow.ui.components.library.PlaylistSortOrder
import io.github.aedev.flow.ui.components.library.sortedForPlaylist

/** A playlist row as the Mac keeps it; a number that isn't known is 0. */
class SharedPlaylistVideo(
    val id: String,
    val title: String,
    val channelName: String,
    val channelId: String,
    val thumbnailUrl: String,
    val channelThumbnailUrl: String,
    val durationSeconds: Int,
    val viewCount: Long,
    val uploadDate: String,
)

/** Android's playlist sorting and playlist files. */
object FlowPlaylist {
    /**
     * The ids of [videos], given in the playlist's own order, sorted by Android's order with the
     * storage name [order]. The Mac keeps no date added, so those orders go by position.
     */
    fun sortedIds(videos: List<SharedPlaylistVideo>, order: String): List<String> =
        videos.map { it.video() }.sortedForPlaylist(PlaylistSortOrder.fromStorageValue(order)).map { it.id }

    /** The file Android exports and imports. */
    fun fileText(name: String, videos: List<SharedPlaylistVideo>, nowMillis: Long): String =
        PlaylistFileCodec.encode(name, "", videos.map { it.video() }, nowMillis)

    fun fileName(playlistName: String): String = PlaylistFileCodec.fileName(playlistName)

    private fun SharedPlaylistVideo.video() =
        Video(
            id = id,
            title = title,
            channelName = channelName,
            channelId = channelId,
            thumbnailUrl = thumbnailUrl,
            duration = durationSeconds,
            viewCount = viewCount,
            uploadDate = uploadDate,
            channelThumbnailUrl = channelThumbnailUrl,
        )
}
