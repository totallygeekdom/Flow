package facade

import io.github.aedev.flow.shared.SharedQueue
import io.github.aedev.flow.shared.SharedQueueAdd
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The rules themselves are tested on Android; these check that the facade passes them on. */
class SharedQueueTests {
    private fun queueOf(vararg ids: String, start: Int = 0) =
        SharedQueue().apply { setQueue(ids.toList(), start, "Playlist", shuffle = false) }

    @Test
    fun addingWithNothingPlayingStartsTheVideo() {
        val queue = SharedQueue()
        assertEquals(SharedQueueAdd.START, queue.append("a", playingId = null))
        assertEquals("a", queue.currentId)
        assertFalse(queue.isVisible)
        assertFalse(queue.hasNext)
    }

    @Test
    fun addingWhileAVideoPlaysBuildsAQueueAroundIt() {
        val queue = SharedQueue()
        assertEquals(SharedQueueAdd.CREATED, queue.append("b", playingId = "a"))
        assertEquals(SharedQueueAdd.INSERTED, queue.addNext("c", playingId = "a"))
        assertEquals(listOf("a", "c", "b"), queue.ids)
        assertEquals("a", queue.currentId)
        assertTrue(queue.isVisible)
    }

    @Test
    fun onlyVideosTheQueueMovedToStartFromTheBeginning() {
        val queue = queueOf("a", "b", "c", start = 1)
        assertFalse(queue.isReachedByAdvance("b"))
        assertEquals("c", queue.moveTo(queue.nextIndex))
        assertTrue(queue.isReachedByAdvance("c"))
        assertEquals(-1, queue.nextIndex)
        queue.setLooping(true)
        assertEquals(0, queue.nextIndex)
    }

    @Test
    fun aPlaylistWithMoreToLoadStillHasANextVideo() {
        val queue = queueOf("a")
        assertFalse(queue.hasNext)
        queue.morePending = true
        assertTrue(queue.hasNext)
        assertEquals(-1, queue.nextIndex)
        assertEquals(1, queue.appendPage(queue.generation, listOf("a", "b")))
        assertEquals(1, queue.nextIndex)
        assertEquals(0, queue.appendPage(queue.generation - 1, listOf("z")))
    }

    @Test
    fun removingCanBeUndoneUnlessTheQueueWasReplaced() {
        val queue = queueOf("a", "b", "c", start = 2)
        assertNull(queue.removeAt(2))
        val removed = assertNotNull(queue.removeAt(0))
        assertEquals(1, queue.currentIndex)
        assertTrue(queue.restore(removed))
        assertEquals(listOf("a", "b", "c"), queue.ids)
        assertEquals(2, queue.currentIndex)
        queue.clear()
        assertFalse(queue.restore(removed))
    }

    @Test
    fun shuffleKeepsTheCurrentVideoAndCanBeTurnedOff() {
        val queue = queueOf("a", "b", "c", "d", start = 2)
        assertTrue(queue.setShuffled(true))
        assertEquals("c", queue.currentId)
        assertEquals(0, queue.currentIndex)
        assertTrue(queue.setShuffled(false))
        assertEquals(listOf("a", "b", "c", "d"), queue.ids)
        assertEquals(2, queue.currentIndex)
    }

    @Test
    fun deadVideosAreSkippedTwiceInARowAtMost() {
        val queue = queueOf("a", "b", "c", "d")
        assertTrue(queue.trySkipAbandoned())
        assertTrue(queue.trySkipAbandoned())
        assertFalse(queue.trySkipAbandoned())
        queue.onPlaybackStarted()
        assertTrue(queue.trySkipAbandoned())
    }

    @Test
    fun historyRemembersWhatWasOpenedBefore() {
        val queue = SharedQueue()
        queue.recordOpened("a")
        queue.recordOpened("b")
        assertTrue(queue.canGoBackInHistory)
        assertEquals("a", queue.previousInHistory())
        assertFalse(queue.canGoBackInHistory)
    }
}
