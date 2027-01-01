package subscriptions

import io.github.aedev.flow.data.local.PlayerPreferences
import io.github.aedev.flow.data.subscriptions.ChannelRssClient
import io.github.aedev.flow.data.subscriptions.ChannelRssParser
import io.github.aedev.flow.shared.FlowSubscriptions
import io.github.aedev.flow.shared.SharedNotificationsState
import io.github.aedev.flow.shared.SharedSubscription
import io.github.aedev.flow.shared.SharedSubscriptionsState
import io.github.aedev.flow.shared.SharedWatch
import java.nio.file.Files
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout

private fun entry(id: String, path: String, published: Instant) =
    """
    <entry>
      <yt:videoId>$id</yt:videoId>
      <title>Title &amp; $id</title>
      <link rel="alternate" href="https://www.youtube.com/$path"/>
      <published>${published.toString().substringBefore('.').removeSuffix("Z")}+00:00</published>
      <media:group>
        <media:title>Title &amp; $id</media:title>
        <media:thumbnail url="https://i.ytimg.com/vi/$id/hqdefault.jpg" width="480" height="360"/>
        <media:community><media:statistics views="42"/></media:community>
      </media:group>
    </entry>
    """

private fun feed(vararg entries: String) =
    """<?xml version="1.0" encoding="UTF-8"?>
    <feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns:media="http://search.yahoo.com/mrss/" xmlns="http://www.w3.org/2005/Atom">
      <author><name>A channel</name></author>
      ${entries.joinToString("")}
    </feed>"""

private val yesterday: Instant = Instant.now().minusSeconds(86_400)

class SubscriptionsTests {
    @Test
    fun readsAChannelFeedAndTellsShortsFromVideos() {
        val parsed =
            ChannelRssParser.parse(
                feed(entry("video000001", "watch?v=video000001", yesterday), entry("short000001", "shorts/short000001", yesterday)),
            )
        assertEquals("A channel", parsed.channelName)
        assertEquals(listOf("video000001", "short000001"), parsed.entries.map { it.videoId })
        assertEquals("Title & video000001", parsed.entries[0].title)
        assertEquals(listOf(false, true), parsed.entries.map { it.isShort })
        assertEquals(42L, parsed.entries[0].viewCount)
        assertEquals(yesterday.epochSecond, parsed.entries[0].publishedAtMillis / 1000)
    }

    @Test
    fun aMissingChannelFeedFallsBackToItsUploadsPlaylist() =
        runBlocking {
            val asked = mutableListOf<String>()
            val client = ChannelRssClient()
            client.transport = { url ->
                asked += url
                if ("channel_id" in url) 404 to "" else 200 to feed(entry("video000002", "watch?v=video000002", yesterday))
            }
            val result = client.fetch("UCabc")
            assertEquals("video000002", result.getOrThrow().entries.single().videoId)
            assertTrue(asked.last().endsWith("playlist_id=UUabc"))
        }

    /** The whole path: fetch, sort and filter through Android's ViewModel, then reopen with nothing to fetch. */
    @Test
    fun showsTheFeedAndRemembersItAfterARelaunch() =
        runBlocking {
            val directory = Files.createTempDirectory("flow-subs").toString()
            val subscriptions = listOf(SharedSubscription("UCzed", "Zed", ""), SharedSubscription("UCamy", "Amy", ""))
            FlowSubscriptions.restart(directory)
            FlowSubscriptions.fakeFeeds { url ->
                val id = if ("UCzed" in url) "videozed001" else "videoamy001"
                200 to feed(entry(id, "watch?v=$id", yesterday))
            }
            FlowSubscriptions.setSubscriptions(subscriptions)

            val first = state { it.videos.size == 2 }
            assertEquals(setOf("videozed001", "videoamy001"), first.videos.map { it.video.id }.toSet())
            assertEquals(listOf("Zed", "Amy"), first.channels.map { it.name })

            FlowSubscriptions.setSortMode("NAME_ASC")
            FlowSubscriptions.togglePin("UCzed")
            val sorted = state { it.sortMode == "NAME_ASC" && it.pinnedCount == 1 }
            assertEquals(listOf("Amy", "Zed"), sorted.channels.map { it.name })
            assertEquals(listOf("Zed", "Amy"), sorted.quickAccess.map { it.name })

            FlowSubscriptions.createGroup("Music", listOf("UCamy"), inAll = true)
            state { it.chips.any { chip -> chip.name == "Music" } }
            FlowSubscriptions.selectGroup("Music")
            val grouped = state { it.selectedChip == "Music" && it.videos.size == 1 }
            assertEquals("videoamy001", grouped.videos.single().video.id)
            FlowSubscriptions.selectGroup(null)

            // Forget when the channels were fetched, so they are due again and this time fail.
            java.io.File(directory, "subscription_fetched.json").delete()
            FlowSubscriptions.restart(directory)
            FlowSubscriptions.fakeFeeds { 500 to "" }
            FlowSubscriptions.setSubscriptions(subscriptions)
            val reopened = state { it.failedChannelNames.size == 2 && !it.isLoading && it.processedChannels == 0 }
            assertEquals(2, reopened.videos.size, "a channel that can't be reached keeps its stored videos")
            assertEquals("NAME_ASC", reopened.sortMode)
            assertEquals(listOf("Zed", "Amy"), reopened.quickAccess.map { it.name })
            assertEquals(listOf("Music"), reopened.chips.map { it.name })
        }

    /** The Shorts player's queue, the Posts scope and the setting for videos YouTube won't play. */
    @Test
    fun queuesShortsScopesPostsAndHidesUnplayableVideos() =
        runBlocking {
            val directory = Files.createTempDirectory("flow-subs").toString()
            FlowSubscriptions.restart(directory)
            FlowSubscriptions.fakeFeeds { url ->
                val id = if ("UCzed" in url) "zed" else "amy"
                200 to
                    feed(
                        entry("video${id}0001", "watch?v=video${id}0001", yesterday),
                        entry("short${id}0001", "shorts/short${id}0001", yesterday),
                    )
            }
            FlowSubscriptions.setHistory(
                listOf(SharedWatch("shortamy0001", "UCamy", 60_000, 60_000, System.currentTimeMillis(), isShort = true)),
            )
            FlowSubscriptions.setSubscriptions(
                listOf(SharedSubscription("UCzed", "Zed", ""), SharedSubscription("UCamy", "Amy", "")),
            )
            state { it.videos.any { row -> row.video.id == "videoamy0001" } && it.videos.any { row -> row.video.id == "videozed0001" } }

            // Rows show while a refresh is still running; wait until they are stored.
            state { !it.isLoading && it.lastRefreshText != null }
            assertEquals(listOf("shortzed0001"), FlowSubscriptions.shortsQueue("shortzed0001").map { it.video.id })
            assertTrue(FlowSubscriptions.shortsQueue("shortamy0001").any { it.video.id == "shortamy0001" })

            FlowSubscriptions.createGroup("Music", listOf("UCamy"), inAll = true)
            state { it.chips.any { chip -> chip.name == "Music" } }
            FlowSubscriptions.selectGroup("Music")
            assertEquals(listOf("UCamy"), state { it.selectedChip == "Music" }.postsScope)
            FlowSubscriptions.selectGroup(null)

            PlayerPreferences.set("hideUnplayableSubscriptions", true)
            FlowSubscriptions.addUnplayable(listOf("videozed0001"))
            state { it.selectedChip == null && it.videos.none { row -> row.video.id == "videozed0001" } }
            FlowSubscriptions.removeUnplayable(listOf("videozed0001"))
            state { it.videos.any { row -> row.video.id == "videozed0001" } }
            PlayerPreferences.set("hideUnplayableSubscriptions", false)
        }

    /** The bell, the background check and the notifications list. */
    @Test
    fun checksBelledChannelsAndListsNewUploads() =
        runBlocking {
            val directory = Files.createTempDirectory("flow-subs").toString()
            val subscriptions = listOf(SharedSubscription("UCzed", "Zed", ""), SharedSubscription("UCamy", "Amy", ""))
            val old = entry("videozed0001", "watch?v=videozed0001", yesterday)
            var entries = arrayOf(old)
            FlowSubscriptions.restart(directory)
            FlowSubscriptions.fakeFeeds { url ->
                if ("UCzed" in url) 200 to feed(*entries) else 200 to feed(entry("videoamy0001", "watch?v=videoamy0001", yesterday))
            }
            FlowSubscriptions.setSubscriptions(subscriptions)
            state { !it.isLoading && it.lastRefreshText != null }
            assertEquals(emptyList(), FlowSubscriptions.checkForNewUploads { "" }.notices, "no bell is on")

            FlowSubscriptions.setChannelBell("UCzed", true)
            assertEquals(listOf("UCzed"), inbox { it.belledChannelIds.isNotEmpty() }.belledChannelIds)
            FlowSubscriptions.checkForNewUploads { "" }
            entries = arrayOf(entry("videozed0002", "watch?v=videozed0002", Instant.now().plusSeconds(5)), old)
            val found = FlowSubscriptions.checkForNewUploads { "" }
            assertEquals(listOf("videozed0002"), found.notices.map { it.videoId })
            assertEquals("Zed", found.notices.single().channelName)

            val listed = inbox { list -> list.items.any { it.videoId == "videozed0002" } }
            assertEquals(1, listed.items.count { it.videoId == "videozed0002" })
            assertTrue(listed.unreadCount > 0)
            FlowSubscriptions.markNotificationsRead()
            inbox { it.unreadCount == 0 }

            // The list and the bell survive a relaunch.
            FlowSubscriptions.restart(directory)
            FlowSubscriptions.setSubscriptions(subscriptions)
            val reopened = inbox { it.items.isNotEmpty() }
            assertEquals(listOf("UCzed"), reopened.belledChannelIds)
            FlowSubscriptions.clearNotifications()
            inbox { it.items.isEmpty() }
            Unit
        }

    private suspend fun inbox(ready: (SharedNotificationsState) -> Boolean): SharedNotificationsState {
        val latest = MutableStateFlow<SharedNotificationsState?>(null)
        val observer = FlowSubscriptions.observeNotifications { latest.value = it }
        return try {
            withTimeout(60_000) { latest.filterNotNull().first(ready) }
        } finally {
            observer.cancel()
        }
    }

    private suspend fun state(ready: (SharedSubscriptionsState) -> Boolean): SharedSubscriptionsState {
        val latest = MutableStateFlow<SharedSubscriptionsState?>(null)
        val observer = FlowSubscriptions.observe { latest.value = it }
        FlowSubscriptions.load()
        return try {
            withTimeout(60_000) { latest.filterNotNull().first(ready) }
        } catch (e: kotlinx.coroutines.TimeoutCancellationException) {
            val last = latest.value
            throw AssertionError(
                "Never ready: videos=${last?.videos?.map { it.video.id }} channels=${last?.channels?.map { it.name }} " +
                    "failed=${last?.failedChannelNames} chips=${last?.chips?.map { it.name }}",
            )
        } finally {
            observer.cancel()
        }
    }
}
