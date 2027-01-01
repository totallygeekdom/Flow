package io.github.aedev.flow.sync.apply

import io.github.aedev.flow.sync.canonical.CanonicalLike
import io.github.aedev.flow.sync.canonical.CanonicalNote
import io.github.aedev.flow.sync.canonical.CanonicalPlaylist
import io.github.aedev.flow.sync.canonical.CanonicalSubscriptionGroup
import io.github.aedev.flow.sync.canonical.CanonicalWatchHistory
import io.github.aedev.flow.sync.identity.Hlc
import io.github.aedev.flow.sync.protocol.SyncCollection
import io.github.aedev.flow.sync.protocol.SyncSerialization

/**
 * Twin of Android's SyncDataAccess, which reads Room and DataStore. Here the Mac app hands over what
 * its library holds as canonical records, and these reads return them, stamped as Android's mappers do.
 */
class SyncDataAccess {
    /** The library's records, one JSON line each, by collection. */
    var records: Map<String, List<String>> = emptyMap()

    private fun lines(collection: String) = records[collection].orEmpty()

    fun readWatchHistory(node: String): List<CanonicalWatchHistory> =
        SyncSerialization.decodeWatchHistory(lines(SyncCollection.WATCH_HISTORY))
            .map { it.copy(hlc = Hlc(it.watchedAtMs, 0, node).encode()) }

    fun readWatchHistoryPage(
        node: String,
        afterVideoId: String,
        limit: Int,
    ): List<CanonicalWatchHistory> =
        readWatchHistory(node).filter { it.videoId > afterVideoId }.sortedBy { it.videoId }.take(limit)

    fun readWatchHistoryKeys(
        afterVideoId: String,
        limit: Int,
    ): List<String> =
        SyncSerialization.decodeWatchHistory(lines(SyncCollection.WATCH_HISTORY))
            .map { it.videoId }.filter { it > afterVideoId }.sorted().take(limit)

    fun readWatchHistoryOf(
        node: String,
        videoIds: Collection<String>,
    ): List<CanonicalWatchHistory> {
        val wanted = videoIds.toHashSet()
        return readWatchHistory(node).filter { it.videoId in wanted }
    }

    fun readLikes(node: String): List<CanonicalLike> =
        SyncSerialization.decodeLikes(lines(SyncCollection.LIKES))
            .map { it.copy(hlc = Hlc(it.updatedAtMs, 0, node).encode()) }

    /** The Mac has no notes with ids and edit times, and no subscription groups, so neither is sent. */
    fun readNotes(): List<CanonicalNote> = emptyList()

    fun readSubscriptions(hlc: String): List<CanonicalSubscriptionGroup> = emptyList()

    fun readPlaylists(hlc: String): List<CanonicalPlaylist> = SyncSerialization.decodePlaylists(lines(SyncCollection.PLAYLISTS))
}
