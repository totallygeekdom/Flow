package facade

import io.github.aedev.flow.shared.SharedLibrarySync
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.sync.canonical.CanonicalLike
import io.github.aedev.flow.sync.canonical.CanonicalPlaylist
import io.github.aedev.flow.sync.canonical.CanonicalPlaylistItem
import io.github.aedev.flow.sync.canonical.CanonicalSubscribedChannel
import io.github.aedev.flow.sync.canonical.CanonicalWatchHistory
import io.github.aedev.flow.sync.protocol.SyncSerialization
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.test.runTest

/** Two made-up devices, each a library and its sync state, merging as the Mac app will. */
class SharedLibrarySyncTests {
    private data class Library(
        val history: List<CanonicalWatchHistory> = emptyList(),
        val playlists: List<CanonicalPlaylist> = emptyList(),
        val likes: List<CanonicalLike> = emptyList(),
        val channels: List<CanonicalSubscribedChannel> = emptyList(),
    ) {
        fun records(): Map<String, List<String>> =
            mapOf(
                "watch_history" to SyncSerialization.encodeWatchHistory(history).lines,
                "playlists" to SyncSerialization.encodePlaylists(playlists).lines,
                "likes" to SyncSerialization.encodeLikes(likes).lines,
                "subscribed_channels" to SyncSerialization.encodeSubscribedChannels(channels).lines,
            )
    }

    private class Device(var library: Library) {
        val sync = SharedLibrarySync("build/test-libraries/${Random.nextLong()}".also { File(it).mkdirs() })

        /** Takes what [other] sends; [keep] stands for what the app's library can hold. */
        suspend fun receive(
            other: Device,
            keep: (Library) -> Library = { it },
        ) {
            val incoming = other.sync.export(other.library.records())
            val merged = sync.merge(library.records(), incoming)
            library =
                keep(
                    Library(
                        history =
                            SyncSerialization.decodeWatchHistory(merged.getValue("watch_history")).filterNot { it.deleted },
                        playlists =
                            SyncSerialization.decodePlaylists(merged.getValue("playlists")).filterNot { it.deleted }
                                .map { p -> p.copy(updatedHlc = "", items = p.items.filterNot { it.deleted }.map { it.copy(hlc = "") }) },
                        likes = SyncSerialization.decodeLikes(merged.getValue("likes")).filter { it.state == "liked" },
                        channels = SyncSerialization.decodeSubscribedChannels(merged.getValue("subscribed_channels")).filterNot { it.deleted },
                    ),
                )
            sync.settle(library.records(), merged)
        }
    }

    private fun watched(
        id: String,
        at: Long,
        progress: Double = 0.5,
    ) = CanonicalWatchHistory(videoId = id, title = "Video $id", watchedAtMs = at, progress = progress, durationSeconds = 100)

    private fun liked(
        id: String,
        at: Long,
    ) = CanonicalLike(kind = "video", id = id, state = "liked", updatedAtMs = at, title = "Video $id")

    private fun channel(
        id: String,
        at: Long,
    ) = CanonicalSubscribedChannel(channelId = id, name = "Channel $id", subscribedAtMs = at)

    private fun playlist(vararg videos: String) =
        CanonicalPlaylist(
            syncId = "mix",
            title = "Mix",
            createdAtMs = 10,
            items = videos.mapIndexed { at, id -> CanonicalPlaylistItem(videoId = id, position = at.toLong(), addedAtMs = 10) },
        )

    private fun Device.historyIds() = library.history.map { it.videoId }.sorted()

    private fun Device.channelIds() = library.channels.map { it.channelId }.sorted()

    private fun Device.likeIds() = library.likes.map { it.id }.sorted()

    private fun Device.playlistVideos() = library.playlists.single().items.map { it.videoId }.sorted()

    private fun pair() =
        Device(
            Library(listOf(watched("m", 100), watched("both", 100, 0.9)), listOf(playlist("m1")), listOf(liked("ml", 1)), listOf(channel("mc", 1))),
        ) to
            Device(
                Library(listOf(watched("p", 200), watched("both", 300, 0.2)), listOf(playlist("p1")), listOf(liked("pl", 2)), listOf(channel("pc", 2))),
            )

    @Test
    fun aFirstSyncKeepsEverythingFromBothSides() =
        runTest {
            val (mac, phone) = pair()
            mac.receive(phone)
            phone.receive(mac)
            for (device in listOf(mac, phone)) {
                assertEquals(listOf("both", "m", "p"), device.historyIds())
                assertEquals(listOf("m1", "p1"), device.playlistVideos())
                assertEquals(listOf("ml", "pl"), device.likeIds())
                assertEquals(listOf("mc", "pc"), device.channelIds())
                // Watched on both: the later time and the furthest position.
                val both = device.library.history.single { it.videoId == "both" }
                assertEquals(300L to 0.9, both.watchedAtMs to both.progress)
            }
        }

    @Test
    fun aRemovalReachesTheOtherDeviceAndStaysRemoved() =
        runTest {
            val (mac, phone) = pair()
            mac.receive(phone)
            phone.receive(mac)

            mac.library =
                mac.library.copy(
                    history = mac.library.history.filterNot { it.videoId == "p" },
                    playlists = mac.library.playlists.map { p -> p.copy(items = p.items.filterNot { it.videoId == "p1" }) },
                    likes = mac.library.likes.filterNot { it.id == "pl" },
                    channels = mac.library.channels.filterNot { it.channelId == "pc" },
                )
            phone.receive(mac)
            mac.receive(phone)
            for (device in listOf(mac, phone)) {
                assertEquals(listOf("both", "m"), device.historyIds())
                assertEquals(listOf("m1"), device.playlistVideos())
                assertEquals(listOf("ml"), device.likeIds())
                assertEquals(listOf("mc"), device.channelIds())
            }
        }

    @Test
    fun aRemovedPlaylistStaysRemoved() =
        runTest {
            val (mac, phone) = pair()
            mac.receive(phone)
            phone.receive(mac)

            phone.library = phone.library.copy(playlists = emptyList())
            mac.receive(phone)
            phone.receive(mac)
            assertEquals(emptyList(), mac.library.playlists)
            assertEquals(emptyList(), phone.library.playlists)
        }

    @Test
    fun whatTheMacCannotHoldIsNotRemovedFromThePhone() =
        runTest {
            val (mac, phone) = pair()
            val oneEntry = { library: Library -> library.copy(history = library.history.sortedByDescending { it.watchedAtMs }.take(1)) }
            mac.receive(phone)
            phone.receive(mac)
            // Everything was synced once; then the Mac could only keep the newest entry.
            mac.receive(phone, keep = oneEntry)
            assertEquals(1, mac.library.history.size)
            phone.receive(mac)
            assertEquals(listOf("both", "m", "p"), phone.historyIds())
        }

    /** Lines copied from what FlowCore's LibraryRecords writes, so the two sides agree on the format. */
    @Test
    fun readsTheRecordsTheMacAppWrites() =
        runTest {
            val mac =
                mapOf(
                    "watch_history" to
                        listOf(
                            """{"channelId":"","channelName":"C","durationSeconds":100,"isShort":false,"progress":0,"thumbnailUrl":"","title":"A/B \"q\"","videoId":"h1","watchedAtMs":1000000}""",
                        ),
                    "likes" to
                        listOf(
                            """{"channelName":"C","id":"l1","kind":"video","state":"liked","thumbnailUrl":"","title":"L","updatedAtMs":2000}""",
                        ),
                    "playlists" to
                        listOf(
                            """{"isProtected":true,"isUserCreated":true,"items":[{"addedAtMs":0,"channelId":"","channelName":"C","durationSeconds":0,"position":0,"thumbnailUrl":"","title":"W","videoId":"w1"}],"origin":"local","syncId":"reserved:watch-later","title":"Watch Later"}""",
                            """{"isUserCreated":false,"items":[],"origin":"youtube","syncId":"PL1","title":"Saved","youtubeId":"PL1"}""",
                        ),
                    "subscribed_channels" to listOf("""{"avatarUrl":"","channelId":"UCa","name":"A","subscribedAtMs":0}"""),
                )
            val merged = Device(Library()).sync.merge(mac, mac)
            assertEquals(mac.mapValues { it.value.size }, merged.mapValues { it.value.size })
            assertEquals("A/B \"q\"", SyncSerialization.decodeWatchHistory(merged.getValue("watch_history")).single().title)
        }
}
