package facade

import io.github.aedev.flow.shared.FlowImport
import io.github.aedev.flow.shared.SharedImportException
import io.github.aedev.flow.shared.SharedImportSearch
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import kotlinx.coroutines.runBlocking

/** Every file here is made up. */
class FlowImportTests {
    private val channel = "UC" + "a".repeat(22)

    private fun entry(link: String, extra: String = "") =
        """<div class="outer-cell"><div class="content-cell mdl-typography--body-1">Watched <a href="$link">A &amp; B</a><br>""" +
            """<a href="https://www.youtube.com/channel/$channel">Maker</a></div>$extra</div>"""

    @Test
    fun readsAWholeTakeout() = runBlocking {
        val takeout = FlowImport.takeout()
        val folder = "Takeout/YouTube and YouTube Music"
        val files =
            mapOf(
                "$folder/subscriptions/subscriptions.csv" to
                    "Channel Id,Channel Url,Channel Title\n$channel,http://www.youtube.com/channel/$channel,\"Maker, Inc\"\n",
                "$folder/playlists/playlists.csv" to
                    "a,b,c,d,e,f,g,h,i,j,k\nPL0123456789abcdefgh,,,,2024-01-02T03:04:05+00:00,,,,,,Trips\n",
                "$folder/playlists/Trips-videos.csv" to "Video ID,Added\naaaaaaaaaaa,2024-01-02T03:04:05+00:00\nbbbbbbbbbbb,\n",
                "$folder/playlists/Watch later-videos.csv" to "Video ID,Added\nccccccccccc,\n",
                "$folder/history/watch-history.html" to
                    entry("https://www.youtube.com/watch?v=ddddddddddd") +
                    entry("https://music.youtube.com/watch?v=eeeeeeeeeee"),
                "Takeout/My Activity/YouTube/MyActivity.json" to
                    """[{"title":"Liked Song","titleUrl":"https://www.youtube.com/watch?v=fffffffffff",
                        "time":"2024-05-05T00:00:00Z","subtitles":[{"name":"Maker","url":"https://www.youtube.com/channel/$channel"}]},
                        {"title":"Searched for x","titleUrl":"https://www.youtube.com/results?search_query=red+kites","time":"2024-05-05T00:00:00Z"}]""",
            )
        for ((name, text) in files) {
            assertTrue(takeout.wants(name), name)
            takeout.add(name, text)
        }
        assertTrue(!takeout.wants("$folder/videos/clip.mp4"))
        val found = takeout.result()
        assertEquals("Maker, Inc", found.channels.single().name)
        assertEquals(listOf("ddddddddddd", "eeeeeeeeeee"), found.watches.map { it.videoId })
        assertEquals("A & B", found.watches[0].title)
        assertEquals("Maker", found.watches[0].channelName)
        assertEquals(listOf(false, true), found.watches.map { it.isMusic })
        assertEquals("fffffffffff", found.likes.single().videoId)
        assertEquals("red kites", found.searches.single().query)
        val trips = found.playlists.single { !it.watchLater }
        assertEquals("Trips", trips.name)
        assertEquals("yt_takeout_PL0123456789abcdefgh", trips.id)
        assertEquals(listOf("aaaaaaaaaaa", "bbbbbbbbbbb"), trips.videos.map { it.id })
        assertEquals(listOf("ccccccccccc"), found.playlists.single { it.watchLater }.videos.map { it.id })
        assertFailsWith<SharedImportException> { FlowImport.takeout().result() }
        Unit
    }

    @Test
    fun readsTheSingleFiles() = runBlocking {
        val history =
            FlowImport.watchHistory(
                """[{"title":"Watched One","titleUrl":"https://www.youtube.com/watch?v=aaaaaaaaaaa","time":"2024-01-01T00:00:00.000Z"},
                    {"title":"Watched Ad","titleUrl":"https://www.youtube.com/watch?v=bbbbbbbbbbb","details":[{"name":"ad"}]}]""",
            )
        assertEquals("One", history.watches.single().title)
        val freeTube =
            FlowImport.watchHistory(
                """{"videoId":"aaaaaaaaaaa","title":"Two","author":"Maker","lengthSeconds":100,"watchProgress":0.25,"timeWatched":5}""",
            )
        assertEquals(25_000L, freeTube.watches.single().positionMs)
        assertFailsWith<SharedImportException> { FlowImport.watchHistory("nonsense") }

        val later = FlowImport.playlistCsv("Saved-videos.csv", "Video ID,Added\naaaaaaaaaaa,x\n", watchLater = true)
        assertTrue(later.playlists.single().watchLater)
        assertEquals("Saved", FlowImport.playlistCsv("Saved-videos(1).csv", "aaaaaaaaaaa\n", false).playlists.single().name)

        val subs = FlowImport.libreTubeSubscriptions("""{"subscriptions":[{"channelId":"$channel","name":"Maker"}]}""")
        assertEquals("Maker", subs.channels.single().name)
        val lists =
            FlowImport.libreTubePlaylists(
                """{"localPlaylists":[{"playlist":{"name":"Mine"},"videos":[{"videoId":"aaaaaaaaaaa","title":"T","duration":61}]}],
                    "playlists":[{"name":"Piped","videos":["https://youtu.be/bbbbbbbbbbb?t=1"]}]}""",
            )
        assertEquals(listOf("Mine", "Piped"), lists.playlists.map { it.name })
        assertEquals(61, lists.playlists[0].videos.single().durationSeconds)
        assertEquals("bbbbbbbbbbb", lists.playlists[1].videos.single().id)

        val csv = FlowImport.youTubeSubscriptions("h\n$channel,url,Name, with comma\nshort,line\n")
        assertEquals("Name, with comma", csv.channels.single().name)

        val merged =
            FlowImport.importSearches("", listOf(SharedImportSearch("Kites", 2, false), SharedImportSearch("kites", 1, false)), 10, false, 90)
        assertEquals(1, merged.kept)
    }
}
