package io.github.aedev.flow.data.local.dao

import io.github.aedev.flow.data.local.entity.DownloadItemStatus

/** Android's row of the download queue (DownloadDao), without Room. */
data class QueuedDownload(
    val videoId: String,
    val status: DownloadItemStatus,
)
