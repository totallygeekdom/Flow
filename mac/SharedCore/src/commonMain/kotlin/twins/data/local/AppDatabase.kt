// Stand-ins for Android's Room database (app/.../data/local/AppDatabase.kt) as the shared
// Subscriptions code uses it.
package io.github.aedev.flow.data.local

import io.github.aedev.flow.data.local.dao.CacheDao
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow

class DownloadRecord(val videoId: String)

class DownloadWithItems(val download: DownloadRecord)

/** The Mac has no downloads yet, so none count as watched. */
class DownloadDao {
    private val none = MutableStateFlow(emptyList<DownloadWithItems>())

    fun getVideoDownloads(): Flow<List<DownloadWithItems>> = none
}

class AppDatabase(private val cacheDao: CacheDao) {
    private val downloads = DownloadDao()

    fun cacheDao(): CacheDao = cacheDao

    fun downloadDao(): DownloadDao = downloads
}
