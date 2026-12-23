package facade

import io.github.aedev.flow.shared.engineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO
import kotlinx.coroutines.async
import kotlinx.coroutines.job
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlin.test.Test
import kotlin.test.assertEquals

class EngineScopeTests {
    // Run on the Mac too (macosArm64Test): without the handler, Native ends the process here.
    @Test
    fun aFailingBackgroundJobDoesNotEndTheProcessOrTheScope() =
        runBlocking {
            val failures = mutableListOf<String?>()
            val scope = engineScope("test", Dispatchers.IO.limitedParallelism(1)) { failures.add(it.message) }

            scope.launch { error("boom") }.join()
            scope.launch { throw AssertionError("not even an Exception") }.join()

            assertEquals("still working", scope.async { "still working" }.await())
            scope.coroutineContext.job.children.toList().joinAll()
            assertEquals(listOf<String?>("boom", "not even an Exception"), failures)
        }
}
