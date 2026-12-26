// Twin of app/src/main/java/io/github/aedev/flow/data/local/WatchProgressStore.kt: just the flow
// the watched filters read, fed from the history the Mac app hands over.
package io.github.aedev.flow.data.local

import io.github.aedev.flow.data.local.dao.WatchHistoryDao
import io.github.aedev.flow.data.local.dao.WatchProgress
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

class WatchProgressStore(private val history: WatchHistoryDao) {
    val videoProgress: Flow<List<WatchProgress>>
        get() = history.rows.map { rows -> rows.filter { !it.isMusic && !it.isLocal } }
}
