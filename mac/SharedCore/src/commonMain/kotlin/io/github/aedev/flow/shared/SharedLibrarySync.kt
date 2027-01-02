package io.github.aedev.flow.shared

import io.github.aedev.flow.data.stats.DeviceDayTime
import io.github.aedev.flow.sync.canonical.CanonicalWatchTime
import io.github.aedev.flow.shared.compat.Context
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.sync.apply.CollectionLedger
import io.github.aedev.flow.sync.apply.PeerTombstone
import io.github.aedev.flow.sync.apply.SyncChangeLedgerStore
import io.github.aedev.flow.sync.apply.SyncChangeTracker
import io.github.aedev.flow.sync.apply.SyncDataAccess
import io.github.aedev.flow.sync.canonical.CanonicalSubscribedChannel
import io.github.aedev.flow.sync.identity.DeviceIdentity
import io.github.aedev.flow.sync.identity.Hlc
import io.github.aedev.flow.sync.merge.LikesMerger
import io.github.aedev.flow.sync.merge.PlaylistMerger
import io.github.aedev.flow.sync.merge.SubscribedChannelsMerger
import io.github.aedev.flow.sync.merge.WatchHistoryMerger
import io.github.aedev.flow.sync.protocol.SyncCollection
import io.github.aedev.flow.sync.protocol.SyncSerialization

private const val SUBSCRIBED = "subscribed_channels"

/**
 * Merges the Mac's library with another device's, with Android's own change tracker and merge rules.
 * Records are Android's canonical JSON, one per line, by collection name: watch_history, playlists,
 * likes and subscribed_channels, plus watch_time, which goes to the recap. [directory] keeps what was last synced, which is how a removal on
 * this Mac is told apart from something it never had.
 *
 * The order is: [export] to send; [merge] what arrived; write the merged records into the library,
 * dropping those marked deleted; then [settle] with what the library now holds. Never pass a library
 * that failed to load, and never one that trims old items by itself: a missing record means the user
 * removed it.
 */
class SharedLibrarySync(directory: String) {
    private val data = SyncDataAccess()
    private val store = SyncChangeLedgerStore(Context(File(directory)))
    private val identity = DeviceIdentity(File(directory).apply { mkdirs() })
    private val tracker = SyncChangeTracker(data, store, identity)

    /** What this Mac is called in the group, which goes with its watch time. */
    var deviceName = "Mac"

    /**
     * [local] with each record's last change here, plus a tombstone for everything removed since the last sync,
     * and this Mac's watch time once the recap is running.
     */
    suspend fun export(local: Map<String, List<String>>): Map<String, List<String>> {
        data.records = local
        val node = identity.hlcNode()
        val collections = mutableMapOf(
            SyncCollection.WATCH_HISTORY to SyncSerialization.encodeWatchHistory(tracker.watchHistory(node)).lines,
            SyncCollection.PLAYLISTS to SyncSerialization.encodePlaylists(tracker.playlists(node)).lines,
            SyncCollection.LIKES to SyncSerialization.encodeLikes(tracker.likes(node)).lines,
            SyncCollection.SUBSCRIBED_CHANNELS to SyncSerialization.encodeSubscribedChannels(subscribedChannels(node)).lines,
        )
        FlowRecap.linked?.let { time ->
            val hlc = Hlc(identity.editTime(), 0, node).encode()
            val days = time.ownDays(deviceName, hlc).map {
                CanonicalWatchTime(it.id, it.ledger, it.date, it.device, it.videoMs, it.musicMs, it.hlc)
            }
            collections[SyncCollection.WATCH_TIME] = SyncSerialization.encodeWatchTime(days).lines
        }
        return collections
    }

    /** Keeps other devices' watch time in [incoming]; it goes to the recap, not into the library. */
    suspend fun receiveWatchTime(incoming: Map<String, List<String>>) {
        val lines = incoming[SyncCollection.WATCH_TIME] ?: return
        val days = SyncSerialization.decodeWatchTime(lines)
        FlowRecap.linked?.receive(days.map { DeviceDayTime(it.ledger, it.date, it.device, it.videoMs, it.musicMs, it.hlc) })
    }

    /** For each collection in [incoming] that the Mac syncs, what the library should now hold. */
    suspend fun merge(
        local: Map<String, List<String>>,
        incoming: Map<String, List<String>>,
    ): Map<String, List<String>> {
        val mine = export(local)
        val merged = LinkedHashMap<String, List<String>>()
        for ((collection, theirs) in incoming) {
            if (collection == SyncCollection.WATCH_TIME) continue
            val ours = mine[collection] ?: continue
            merged[collection] =
                with(SyncSerialization) {
                    when (collection) {
                        SyncCollection.WATCH_HISTORY ->
                            encodeWatchHistory(WatchHistoryMerger.merge(decodeWatchHistory(ours), decodeWatchHistory(theirs)))
                        SyncCollection.PLAYLISTS -> encodePlaylists(PlaylistMerger.merge(decodePlaylists(ours), decodePlaylists(theirs)))
                        SyncCollection.LIKES -> encodeLikes(LikesMerger.merge(decodeLikes(ours), decodeLikes(theirs)))
                        else ->
                            encodeSubscribedChannels(
                                SubscribedChannelsMerger.merge(decodeSubscribedChannels(ours), decodeSubscribedChannels(theirs)),
                            )
                    }.lines
                }
        }
        return merged
    }

    /**
     * Records the outcome once the library holds it. [written] is what the library holds now: a merged
     * record the Mac couldn't keep is left out of the ledger, so it is never reported as removed.
     */
    suspend fun settle(
        written: Map<String, List<String>>,
        merged: Map<String, List<String>>,
    ) {
        data.records = written
        merged[SyncCollection.WATCH_HISTORY]?.let { lines ->
            val held = data.readWatchHistory("").mapTo(HashSet()) { it.videoId }
            tracker.settleWatchHistory(SyncSerialization.decodeWatchHistory(lines).filter { it.deleted || it.videoId in held })
        }
        merged[SyncCollection.PLAYLISTS]?.let { tracker.settlePlaylists(SyncSerialization.decodePlaylists(it)) }
        merged[SyncCollection.LIKES]?.let { lines ->
            val held = data.readLikes("").mapTo(HashSet()) { "${it.kind}|${it.id}" }
            tracker.settleLikes(SyncSerialization.decodeLikes(lines).filter { it.state != "liked" || "${it.kind}|${it.id}" in held })
        }
        merged[SyncCollection.SUBSCRIBED_CHANNELS]?.let { lines ->
            val peers =
                SyncSerialization.decodeSubscribedChannels(lines).filter { it.deleted }.associate {
                    it.channelId to PeerTombstone(Hlc.decode(it.hlc).physicalMs, it.hlc)
                }
            val held = localChannels("").associate { it.channelId to 1 }
            store.update(SUBSCRIBED) { it.settle(held, emptyMap(), peers) }
            peers.values.maxOfOrNull { it.atMs }?.let(identity::observe)
        }
    }

    private fun localChannels(node: String): List<CanonicalSubscribedChannel> =
        SyncSerialization.decodeSubscribedChannels(data.records[SyncCollection.SUBSCRIBED_CHANNELS].orEmpty())
            .map { it.copy(hlc = Hlc(it.subscribedAtMs, 0, node).encode()) }

    /** Android's repository remembers when a channel was unsubscribed; here the ledger does. */
    private suspend fun subscribedChannels(node: String): List<CanonicalSubscribedChannel> {
        val live = localChannels(node)
        val at = identity.editTime()
        val ledger: CollectionLedger = store.update(SUBSCRIBED) { it.observe(live.associate { c -> c.channelId to 1 }, at) }
        return live +
            ledger.tombstones().map { (channelId, entry) ->
                CanonicalSubscribedChannel(channelId = channelId, hlc = Hlc(entry.atMs, 0, node).encode(), deleted = true)
            }
    }
}
