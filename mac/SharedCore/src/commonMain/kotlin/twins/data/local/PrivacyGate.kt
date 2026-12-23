// Twin of app/.../data/local/PrivacyGate.kt. The Mac app hands the two switches over itself.
package io.github.aedev.flow.data.local

class PrivacyGate(
    private val deepFlowActive: suspend () -> Boolean = { false },
    private val watchHistoryPaused: suspend () -> Boolean = { false },
) {
    suspend fun isDeepFlowActive(): Boolean = deepFlowActive()

    suspend fun isWatchHistoryPaused(): Boolean = watchHistoryPaused()
}
