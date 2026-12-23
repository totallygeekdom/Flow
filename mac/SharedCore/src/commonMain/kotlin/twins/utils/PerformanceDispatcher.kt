// Mac version of the parts of app/src/main/java/io/github/aedev/flow/utils/PerformanceDispatcher.kt
// that the shared YouTube code uses (the rest tunes Android thread pools).
package io.github.aedev.flow.utils

import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO

object PerformanceDispatcher {
    // One at a time: Android's Home code shares plain lists between its jobs, and the Mac's
    // @Synchronized stand-in doesn't lock. Suspended network requests still run side by side.
    val networkIO: CoroutineDispatcher = Dispatchers.IO.limitedParallelism(1)
    val parsing: CoroutineDispatcher = Dispatchers.Default
    val diskIO: CoroutineDispatcher = networkIO
}
