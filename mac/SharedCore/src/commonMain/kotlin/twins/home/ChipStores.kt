package io.github.aedev.flow.data.local.dao

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.shared.MacHomeData

/** Twin of the one VideoDao read the chips make: what saved playlists already know about these ids. */
class VideoDao {
    class Row(private val video: Video) {
        val id: String get() = video.id
        val uploadDate: String get() = video.uploadDate

        fun toDomain(): Video = video
    }

    suspend fun getVideosByIds(ids: List<String>): List<Row> {
        val wanted = ids.toHashSet()
        return MacHomeData.playlistVideos.value.filter { it.id in wanted }.map(::Row)
    }
}
