package io.github.aedev.flow.shared

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.playlist.PlaylistFileCodec
import io.github.aedev.flow.data.playlist.PlaylistFileKind
import io.github.aedev.flow.data.playlist.PlaylistFileRead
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

/** What a playlist file holds. [kind] is Android's name for one of its own lists, or empty. */
class SharedPlaylistFile(
    val name: String,
    val about: String,
    val kind: String,
    val videos: List<SharedPlaylistVideo>,
)

/** A file read, or why it wasn't: [tooNew] for one from a newer Flow, else it isn't a playlist. */
class SharedPlaylistRead(
    val file: SharedPlaylistFile?,
    val tooNew: Boolean,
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

    /** As [fileText], with what Android's "Export all" adds: a description and which list this is. */
    fun exportText(
        name: String,
        description: String,
        kind: String,
        videos: List<SharedPlaylistVideo>,
        nowMillis: Long,
    ): String =
        PlaylistFileCodec.encode(
            name,
            description,
            videos.map { it.video() },
            nowMillis,
            kind = PlaylistFileKind.entries.firstOrNull { it.wire == kind },
        )

    /** Reads a playlist file. Music playlists and liked music wait for music mode and read as neither. */
    fun read(text: String): SharedPlaylistRead =
        when (val read = PlaylistFileCodec.decode(text)) {
            PlaylistFileRead.NotAPlaylist -> SharedPlaylistRead(null, false)
            PlaylistFileRead.TooNew -> SharedPlaylistRead(null, true)
            is PlaylistFileRead.Read -> {
                val header = read.file.playlist
                val kind = PlaylistFileKind.of(read.file)
                if (header.isMusic || kind == PlaylistFileKind.LIKED_MUSIC) {
                    SharedPlaylistRead(null, false)
                } else {
                    val videos = read.file.videos.map { it.toVideo() }.map {
                        SharedPlaylistVideo(
                            it.id, it.title, it.channelName, it.channelId, it.thumbnailUrl,
                            it.channelThumbnailUrl, it.duration, it.viewCount, it.uploadDate,
                        )
                    }
                    SharedPlaylistRead(SharedPlaylistFile(header.name.trim(), header.description, kind?.wire.orEmpty(), videos), false)
                }
            }
        }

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
