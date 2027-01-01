package io.github.aedev.flow.shared

import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineName
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlin.coroutines.CoroutineContext

/**
 * A scope for the engine's own background jobs. On Kotlin/Native an exception that escapes a
 * launched coroutine ends the whole app; here it is logged, with its stack trace, and only that
 * job fails. [onFailure] lets a screen stop waiting for the job that died.
 */
internal fun engineScope(
    name: String,
    context: CoroutineContext,
    onFailure: (Throwable) -> Unit = {},
): CoroutineScope =
    CoroutineScope(
        SupervisorJob() + context + CoroutineName(name) +
            CoroutineExceptionHandler { _, error ->
                logEngineFailure(name, error)
                // Throwing from a handler would end the app after all.
                runCatching { onFailure(error) }.onFailure { logEngineFailure(name, it) }
            },
    )

/** Search the Mac's log for "FlowEngine" to read these. */
internal fun logEngineFailure(
    name: String,
    error: Throwable,
) {
    // One line each: the Mac's log cuts long messages off.
    "Background job failed in $name: ${error.stackTraceToString()}"
        .lineSequence()
        .filter { it.isNotBlank() }
        .forEach { platformLog("FlowEngine: $it") }
}
