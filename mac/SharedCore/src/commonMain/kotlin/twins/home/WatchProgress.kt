package io.github.aedev.flow.data.local.dao

/** Twin of the record in data/local/dao/WatchHistoryDao.kt. */
data class WatchProgress(
    val videoId: String,
    val position: Long,
    val duration: Long,
    val timestamp: Long,
    val isMusic: Boolean = false,
    val isLocal: Boolean = false,
    val isShort: Boolean = false,
)
