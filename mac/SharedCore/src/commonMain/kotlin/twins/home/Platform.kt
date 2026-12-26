package io.github.aedev.flow.utils

import io.github.aedev.flow.shared.compat.Context

/** Twin of utils/NetworkState.kt. The Mac keeps last launch's cards up and lets requests fail. */
object NetworkState {
    @Suppress("UNUSED_PARAMETER")
    fun isOnline(context: Context): Boolean = true
}
