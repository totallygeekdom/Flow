// Twin of app/src/main/java/io/github/aedev/flow/notification/SubscriptionInbox.kt. The Mac
// has no notifications list yet, so new uploads are not recorded anywhere.
package io.github.aedev.flow.notification

import io.github.aedev.flow.data.model.Video

class SubscriptionInbox {
    @Suppress("UNUSED_PARAMETER")
    suspend fun record(rows: List<Video>, before: List<Video>, now: Long) = Unit
}
