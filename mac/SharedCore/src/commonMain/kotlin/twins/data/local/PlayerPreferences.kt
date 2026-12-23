package io.github.aedev.flow.data.local

import io.github.aedev.flow.shared.MacHomeData
import io.github.aedev.flow.shared.SharedSettings
import io.github.aedev.flow.shared.compat.Context
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map

/**
 * Twin of the PlayerPreferences settings FlowNeuro and Home read. Android keeps hundreds in a
 * DataStore; on the Mac these come from the Swift app (SharedSettings and MacHomeData).
 */
class PlayerPreferences(@Suppress("UNUSED_PARAMETER") context: Context) {
    val homeTitlePhrases: Flow<Boolean> get() = flowOf(SharedSettings.neuroTitleSearches)

    suspend fun isDeepFlowCurrentlyActive(): Boolean = false

    val trendingRegion: Flow<String> get() = MacHomeData.settings.map { it.region }
    val homeSubscriptionsEnabled: Flow<Boolean> get() = MacHomeData.settings.map { it.subscriptionsOnHome }
    val effectiveHomeShortsShelfEnabled: Flow<Boolean> get() = MacHomeData.settings.map { it.shortsShelf }

    /** Where the rotation through a long subscription list has got to; kept between launches. */
    val homeSubsRotationCursor: Flow<Int>
        get() = flowOf(rotationFile.takeIf { it.exists() }?.let { runCatching { it.readText().trim().toInt() }.getOrNull() } ?: 0)

    suspend fun setHomeSubsRotationCursor(cursor: Int) {
        runCatching { rotationFile.writeText(cursor.toString()) }
    }

    private val rotationFile get() = MacHomeData.requireContext().filesDir.resolve("home_subs_cursor")
}

/** Android's music quality, which its audio picking takes. Downloads always ask for HIGH. */
enum class MusicAudioQuality { AUTO, HIGH, MEDIUM, LOW }
