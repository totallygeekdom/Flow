// Twin of app/src/main/java/io/github/aedev/flow/data/local/dao/NotificationDao.kt: Android's
// notifications table, kept as one JSON file.
package io.github.aedev.flow.data.local.dao

import io.github.aedev.flow.data.local.JsonFile
import io.github.aedev.flow.data.local.entity.NotificationEntity
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.compat.synchronized
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer

@Serializable
private class StoredNotification(
    val id: Int,
    val videoId: String,
    val title: String,
    val channelName: String,
    val thumbnailUrl: String?,
    val timestamp: Long,
    val isRead: Boolean,
    val type: String,
)

class NotificationDao(file: File) {
    private val store = JsonFile(file, ListSerializer(StoredNotification.serializer()))
    private val lock = Any()
    private val rows =
        MutableStateFlow(
            store.read().orEmpty().map {
                NotificationEntity(it.id, it.videoId, it.title, it.channelName, it.thumbnailUrl, it.timestamp, it.isRead, it.type)
            },
        )

    fun getAllNotifications(): Flow<List<NotificationEntity>> = rows

    fun getUnreadCount(): Flow<Int> = rows.map { all -> all.count { !it.isRead } }

    suspend fun insertNotifications(notifications: List<NotificationEntity>) =
        edit { current ->
            var next = current.maxOfOrNull { it.id } ?: 0
            val added = notifications.map { if (it.id == 0) it.copy(id = ++next) else it }
            val replaced = added.mapTo(HashSet()) { it.id }
            current.filterNot { it.id in replaced } + added
        }

    suspend fun existingVideoIds(videoIds: List<String>): List<String> {
        val wanted = videoIds.toHashSet()
        return rows.value.map { it.videoId }.filter { it in wanted }
    }

    suspend fun updateNotification(notification: NotificationEntity) =
        edit { current -> current.map { if (it.id == notification.id) notification else it } }

    suspend fun deleteNotifications(notifications: List<NotificationEntity>) =
        edit { current ->
            val gone = notifications.mapTo(HashSet()) { it.id }
            current.filterNot { it.id in gone }
        }

    suspend fun deleteByVideoIds(videoIds: List<String>) =
        edit { current -> videoIds.toHashSet().let { gone -> current.filterNot { it.videoId in gone } } }

    suspend fun markAllAsRead() = edit { current -> current.map { it.copy(isRead = true) } }

    suspend fun deleteAllNotifications() = edit { emptyList() }

    private fun edit(change: (List<NotificationEntity>) -> List<NotificationEntity>) {
        synchronized(lock) {
            val next = change(rows.value).sortedByDescending { it.timestamp }
            store.write(
                next.map {
                    StoredNotification(it.id, it.videoId, it.title, it.channelName, it.thumbnailUrl, it.timestamp, it.isRead, it.type)
                },
            )
            rows.value = next
        }
    }
}
