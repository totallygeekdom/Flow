package io.github.aedev.flow.sync2.lan

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

/** The part of Android's LanSync that "Play on" reads; the Mac's sessions are in SharedLanSync. */
class LanSync {
    private val seen = MutableStateFlow<Map<String, Long>>(emptyMap())

    /** The members met on this network, with when. */
    val nearby: StateFlow<Map<String, Long>> = seen.asStateFlow()

    fun met(
        did: String,
        at: Long,
    ) = seen.update { it + (did to at) }
}
