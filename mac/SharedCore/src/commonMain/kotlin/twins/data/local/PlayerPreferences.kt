package io.github.aedev.flow.data.local

import io.github.aedev.flow.shared.SharedSettings
import io.github.aedev.flow.shared.compat.Context
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf

/**
 * Twin of the two PlayerPreferences settings FlowNeuro reads. Android keeps hundreds in a
 * DataStore; on the Mac these come from SharedSettings, which the Swift app sets.
 */
class PlayerPreferences(@Suppress("UNUSED_PARAMETER") context: Context) {
    val homeTitlePhrases: Flow<Boolean> get() = flowOf(SharedSettings.neuroTitleSearches)

    suspend fun isDeepFlowCurrentlyActive(): Boolean = false
}
