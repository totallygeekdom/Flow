// Stand-ins for Android's Room database (app/.../data/local/AppDatabase.kt) as the shared
// Subscriptions code uses it.
package io.github.aedev.flow.data.local

import io.github.aedev.flow.data.local.dao.CacheDao
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow

data class DownloadRecord(val videoId: String)

data class DownloadWithItems(val download: DownloadRecord)

/** The downloads the Mac app hands over; a downloaded video counts as watched. */
class DownloadDao {
    private val none = MutableStateFlow(emptyList<DownloadWithItems>())

    fun getVideoDownloads(): Flow<List<DownloadWithItems>> = none

    internal fun replace(downloads: List<DownloadWithItems>) {
        none.value = downloads
    }
}

class AppDatabase(private val cacheDao: CacheDao) {
    private val downloads = DownloadDao()

    fun cacheDao(): CacheDao = cacheDao

    fun downloadDao(): DownloadDao = downloads
}
