// Mac version of the parts of app/src/main/java/io/github/aedev/flow/utils/PerformanceDispatcher.kt
// that the shared YouTube code uses (the rest tunes Android thread pools).
package io.github.aedev.flow.utils

import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO

object PerformanceDispatcher {
    val networkIO: CoroutineDispatcher = Dispatchers.IO
    val parsing: CoroutineDispatcher = Dispatchers.Default
    val diskIO: CoroutineDispatcher = Dispatchers.IO
}
