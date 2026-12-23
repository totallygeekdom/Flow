package io.github.aedev.flow.shared

import io.github.aedev.flow.shared.compat.System

/**
 * Android's Deep Flow: while it is on, nothing teaches the recommendations, searches aren't kept and
 * watches stay out of history unless "Save to watch history" is on. It switches itself off after the
 * chosen hours. The state lives in the same settings the Mac's screens read, with Android's defaults.
 */
object FlowDeepFlow {
    private const val ACTIVE = "deepFlowActive"
    private const val ACTIVATED_AT = "deepFlowActivatedAt"
    private const val EXPIRE_HOURS = "deepFlowExpireHours"
    private const val SAVE_HISTORY = "deepFlowSaveToHistory"
    private const val HOUR_MS = 3_600_000L
    private const val DEFAULT_HOURS = 4L

    /** On, and its time not up. A run-out timer switches it off here, as Android's check does. */
    fun isActive(): Boolean {
        if (!KeyValueStore.boolean(ACTIVE)) return false
        val left = remainingMs() ?: return true
        if (left > 0) return true
        setActive(false)
        return false
    }

    /** Milliseconds until it switches itself off, or null when it stays on. */
    fun remainingMs(): Long? {
        val hours = if (KeyValueStore.has(EXPIRE_HOURS)) KeyValueStore.long(EXPIRE_HOURS) else DEFAULT_HOURS
        val since = KeyValueStore.long(ACTIVATED_AT)
        if (hours == 0L || since == 0L) return null
        return since + hours * HOUR_MS - System.currentTimeMillis()
    }

    fun setActive(active: Boolean) {
        KeyValueStore.set(ACTIVE, active)
        KeyValueStore.set(ACTIVATED_AT, if (active) System.currentTimeMillis() else 0L)
    }

    /** Settings' "Pause watch history". */
    fun watchHistoryPaused(): Boolean = KeyValueStore.boolean("watchHistoryPaused")

    /** Whether a watch may be written to history: paused history and Deep Flow both stop it. */
    fun blocksWatchHistory(): Boolean = watchHistoryPaused() || (isActive() && !KeyValueStore.boolean(SAVE_HISTORY))
}
