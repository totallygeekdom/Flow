package io.github.aedev.flow.data.local

import io.github.aedev.flow.data.local.dao.WatchProgress
import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.shared.MacHomeData
import kotlinx.coroutines.flow.Flow

// Twins of ViewHistory, LikedVideosRepository and PlaylistRepository:
// the reads Home makes, answered from the Swift app's library.

class ViewHistory {
    suspend fun getRecentVideoHistory(limit: Int, includeShorts: Boolean = true): List<VideoHistoryEntry> =
        MacHomeData.history.value
            .asSequence()
            .filter { includeShorts || !it.isShort }
            .sortedByDescending { it.timestamp }
            .take(limit)
            .toList()

    suspend fun getEntries(ids: List<String>): List<VideoHistoryEntry> {
        val wanted = ids.toHashSet()
        return MacHomeData.history.value.filter { it.videoId in wanted }
    }

    // What the Shorts feed seeds itself from and hides.
    suspend fun getRecentTimedVideoHistory(limit: Int): List<VideoHistoryEntry> =
        getRecentVideoHistory(Int.MAX_VALUE, includeShorts = false).filter { it.duration > 0 }.take(limit)

    suspend fun getRecentShorts(limit: Int): List<VideoHistoryEntry> =
        MacHomeData.history.value.filter { it.isShort }.sortedByDescending { it.timestamp }.take(limit)

    suspend fun getShortEntries(videoIds: Collection<String>): List<VideoHistoryEntry> {
        val wanted = videoIds.toHashSet()
        return MacHomeData.history.value.filter { it.isShort && it.videoId in wanted }
    }

    suspend fun getShortProgress(): List<WatchProgress> =
        MacHomeData.history.value
            .filter { it.isShort }
            .map { WatchProgress(it.videoId, it.position, it.duration, it.timestamp, isShort = true) }
}

class LikedVideosRepository {
    fun getLikedVideosFlow(): Flow<List<LikedVideoInfo>> = MacHomeData.liked

    suspend fun dislikedVideoIds(): Set<String> = MacHomeData.disliked.value
}

class PlaylistRepository {
    suspend fun getSavedVideoPlaylistVideos(): List<Video> = MacHomeData.playlistVideos.value

    fun getSavedShortsFlow(): Flow<List<Video>> = MacHomeData.savedShorts
}
