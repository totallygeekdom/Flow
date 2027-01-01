package io.github.aedev.flow.data.local.entity

/** Android's enum from DownloadItemEntity, without Room. */
enum class DownloadItemStatus {
    PENDING,
    DOWNLOADING,
    PAUSED,
    COMPLETED,
    FAILED,
    CANCELLED,
}
