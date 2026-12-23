package io.github.aedev.flow.shared

import io.github.aedev.flow.data.local.entity.NotificationEntity
import io.github.aedev.flow.notification.NewVideoKind
import io.github.aedev.flow.notification.text
import io.github.aedev.flow.shared.compat.R

/** A row of the notifications list. */
class SharedNotification(
    val id: Int,
    val videoId: String,
    val title: String,
    val channelName: String,
    val thumbnailUrl: String,
    val timestampMs: Long,
    val isRead: Boolean,
    val type: String,
)

class SharedNotificationsState(
    /** Newest first. */
    val items: List<SharedNotification>,
    val unreadCount: Int,
    /** The channels with the bell on. */
    val belledChannelIds: List<String>,
)

/** A new upload to post a notification for. [text] is the title, saying when it is a stream or premiere. */
class SharedNotice(
    val videoId: String,
    val title: String,
    val channelName: String,
    val thumbnailUrl: String,
    val text: String,
)

class SharedCheckResult(
    val notices: List<SharedNotice>,
    /** Finished uploads of the channels set to download on their own. */
    val downloads: List<SharedVideo>,
)

internal fun sharedNotification(row: NotificationEntity) =
    SharedNotification(
        row.id, row.videoId, row.title, row.channelName, row.thumbnailUrl.orEmpty(), row.timestamp, row.isRead, row.type,
    )

internal fun SharedNotification.row() =
    NotificationEntity(id, videoId, title, channelName, thumbnailUrl.ifEmpty { null }, timestampMs, isRead, type)

internal fun CheckFindings.shared(startText: (Long) -> String) =
    SharedCheckResult(
        notices =
            alerts.map { entry ->
                val kind: NewVideoKind = entry.kind
                SharedNotice(
                    videoId = entry.videoId,
                    title = entry.videoTitle,
                    channelName = entry.channelName,
                    thumbnailUrl = entry.thumbnailUrl.orEmpty(),
                    text =
                        kind.text(
                            title = entry.videoTitle,
                            startText = startText,
                            string = { res, args -> args.foldIndexed(R.text(res)) { i, text, arg -> text.replace("%${i + 1}\$s", arg.toString()) } },
                        ),
                )
            },
        downloads = downloads.map(::sharedVideo),
    )
