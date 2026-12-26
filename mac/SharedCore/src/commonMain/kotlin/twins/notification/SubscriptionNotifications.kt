// Twin of app/src/main/java/io/github/aedev/flow/notification/SubscriptionNotifications.kt: what
// a check found and the inbox row it becomes. The Mac app posts the notifications itself, in Swift.
package io.github.aedev.flow.notification

import io.github.aedev.flow.data.local.entity.NotificationEntity

object SubscriptionNotifications {
    data class NewVideoEntry(
        val channelName: String,
        val videoTitle: String,
        val videoId: String,
        val thumbnailUrl: String?,
        val kind: NewVideoKind = NewVideoKind.Upload,
    )

    internal fun NewVideoEntry.toInboxEntry() =
        NotificationEntity(
            videoId = videoId,
            title = videoTitle,
            channelName = channelName,
            thumbnailUrl = thumbnailUrl,
            type = "NEW_VIDEO",
        )
}
