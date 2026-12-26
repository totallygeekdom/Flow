package compat

import io.github.aedev.flow.shared.compat.ThreadLocal
import kotlinx.coroutines.DelicateCoroutinesApi
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.newSingleThreadContext
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlin.test.Test
import kotlin.test.assertNotSame
import kotlin.test.assertSame

class ThreadLocalTests {
    /** The stemmers keep state between calls, so two threads must never share one. */
    @OptIn(DelicateCoroutinesApi::class, ExperimentalCoroutinesApi::class)
    @Test
    fun eachThreadHasItsOwnValue() {
        val local = ThreadLocal.withInitial { Any() }
        val other = newSingleThreadContext("other")
        try {
            runBlocking {
                val here = local.get()
                assertSame(here, local.get())
                val there = withContext(other) { local.get() }
                assertNotSame(here, there)
                assertSame(there, withContext(other) { local.get() })
            }
        } finally {
            other.close()
        }
    }
}
