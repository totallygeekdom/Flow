package io.github.aedev.flow.utils

/** Twin of utils/AsyncTrace.kt: Android's systrace sections have no Mac equivalent here. */
suspend fun <T> traced(
    @Suppress("UNUSED_PARAMETER") section: String,
    block: suspend () -> T,
): T = block()
