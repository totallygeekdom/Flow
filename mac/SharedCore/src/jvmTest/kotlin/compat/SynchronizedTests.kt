package compat

import io.github.aedev.flow.data.feed.FeedPrefetchQueue
import kotlin.concurrent.thread
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** Android's @Synchronized functions must really lock in the shared copy. */
class SynchronizedTests {
    @Test
    fun countsEveryResetFromManyThreads() {
        val queue = FeedPrefetchQueue(20, 10)
        queue.onVisible(0, false)
        val before = generation(queue)
        List(8) { thread { repeat(20_000) { queue.reset() } } }.forEach { it.join() }
        assertEquals(before + 160_000, generation(queue))
        assertTrue(queue.isCurrent(before + 160_000))
    }

    private fun generation(queue: FeedPrefetchQueue): Int =
        FeedPrefetchQueue::class.java.getDeclaredField("generation").apply { isAccessible = true }.getInt(queue)
}
