package io.github.aedev.flow.shared

import io.github.aedev.flow.data.local.ChannelSubscription
import io.github.aedev.flow.data.local.NotificationRepository
import io.github.aedev.flow.data.local.PlayerPreferences
import io.github.aedev.flow.data.local.SubscriptionRepository
import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.shorts.ChannelReelIndex
import io.github.aedev.flow.data.subscriptions.ChannelRssClient
import io.github.aedev.flow.data.subscriptions.ChannelRssParser
import io.github.aedev.flow.data.subscriptions.SubscriptionFeedRepository
import io.github.aedev.flow.data.subscriptions.SubscriptionPlayerLookup
import io.github.aedev.flow.data.subscriptions.fetchSubscriptionPlayerMetadata
import io.github.aedev.flow.data.subscriptions.withCheckLookup
import io.github.aedev.flow.notification.CheckedEntry
import io.github.aedev.flow.notification.SubscriptionCheckPlan
import io.github.aedev.flow.notification.SubscriptionNotifications
import io.github.aedev.flow.notification.SubscriptionNotifications.toInboxEntry
import io.github.aedev.flow.notification.lookUpNewVideos
import io.github.aedev.flow.notification.UpcomingReminder
import io.github.aedev.flow.shared.compat.Log
import io.github.aedev.flow.utils.PerformanceDispatcher
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.first

private const val CHANNEL_CHUNK_SIZE = 10
private const val LOOKUP_TIMEOUT_MS = 5_000L
private const val TAG = "SubscriptionCheck"

/** What one check found: the videos to announce and, for automatic downloads, the finished uploads. */
internal class CheckFindings(
    val alerts: List<SubscriptionNotifications.NewVideoEntry>,
    val downloads: List<Video>,
    /** Alerts to queue for the start of what is held back until then. */
    val startAlerts: List<UpcomingReminder> = emptyList(),
)

/** The body of Android's SubscriptionCheckWorker.doWork, which the Mac runs while the app is open. */
internal class SubscriptionCheck(
    private val subscriptions: SubscriptionRepository,
    private val feed: SubscriptionFeedRepository,
    private val rss: ChannelRssClient,
    private val reels: ChannelReelIndex,
    private val preferences: PlayerPreferences,
    private val inbox: NotificationRepository,
) {
    suspend fun run(): CheckFindings {
        val none = CheckFindings(emptyList(), emptyList())
        val alertsWanted = preferences.notificationsEnabled.first() && preferences.notifNewVideosEnabled.first()
        val autoEnabled = preferences.channelAutoDownloadEnabled.first()
        val autoChannels = preferences.autoDownloadChannels.first()
        val autoWanted = autoEnabled && autoChannels.isNotEmpty()
        if (!alertsWanted && !autoWanted) return none

        val plan =
            SubscriptionCheckPlan(
                alertsWanted = alertsWanted,
                announceReelsInFeed = preferences.effectiveSubscriptionShowShorts.first(),
                notifyShorts = preferences.notifShortsEnabled.first(),
                notifyScheduled = preferences.notifScheduledEnabled.first(),
                mutedShorts = preferences.mutedShortsChannels.first(),
                mutedLive = preferences.mutedLiveChannels.first(),
                autoDownloadEnabled = autoEnabled,
                autoChannels = autoChannels,
                includeShorts = preferences.channelAutoDownloadShorts.first(),
            )
        val channels = plan.channelsToPoll(subscriptions.getAllSubscriptions().first())
        if (channels.isEmpty()) return none

        val found = mutableListOf<CheckedEntry>()
        channels.chunked(CHANNEL_CHUNK_SIZE).forEach { chunk ->
            coroutineScope {
                chunk
                    .map { channel ->
                        async {
                            try {
                                check(channel)
                            } catch (e: CancellationException) {
                                throw e
                            } catch (e: Exception) {
                                Log.e(TAG, "Error checking channel ${channel.channelName}", e)
                                emptyList()
                            }
                        }
                    }.awaitAll()
                    .forEach { found.addAll(it) }
            }
        }

        // A collaboration two followed channels both list must still notify once.
        val alerts = found.filter(plan::alert).map { it.video }.distinctBy { it.videoId }
        val downloads = found.filter(plan::download).distinctBy { it.video.videoId }
        val lookups =
            lookUpNewVideos(
                (alerts + downloads.map { it.video }).distinctBy { it.videoId },
                PerformanceDispatcher.networkIO,
                ::lookUp,
            )
        val classified = lookups.videos
        val lookedUp = lookups.found.mapNotNull { (id, lookup) -> lookup.enriched?.let { id to it } }.toMap()
        foldLookupsIntoFeed(lookedUp.values.toList())
        // A channel whose streams are muted: the feed may already have listed one in the inbox.
        val streamIds = lookups.found.filterValues { it.isStream }.keys
        val entries = found.filter(plan::alert).filter { plan.covers(it, isStream = it.video.videoId in streamIds) }
        val alertIds = entries.mapTo(HashSet()) { it.video.videoId }
        inbox.removeVideos(alerts.mapTo(HashSet()) { it.videoId } - alertIds)
        val (announced, held) = classified.filter { it.videoId in alertIds }.partition { plan.announces(it.kind) }
        val channelOf = entries.associate { it.video.videoId to it.channelId }
        if (announced.isNotEmpty()) inbox.recordNew(announced.map { it.toInboxEntry() })

        val kinds = classified.associate { it.videoId to it.kind }
        return CheckFindings(
            alerts = announced,
            startAlerts = held.mapNotNull { plan.startAlert(channelOf.getValue(it.videoId), it) },
            downloads =
                downloads.mapNotNull { entry ->
                    val row = lookedUp[entry.video.videoId]
                    val kind = kinds[entry.video.videoId]
                    if (row == null || kind == null || !SubscriptionCheckPlan.downloadsKind(kind, lookedUp = true)) {
                        null
                    } else {
                        row.copy(
                            title = row.title.ifBlank { entry.video.videoTitle },
                            channelId = row.channelId.ifBlank { entry.channelId },
                            channelName = row.channelName.ifBlank { entry.video.channelName },
                            thumbnailUrl = row.thumbnailUrl.ifBlank { entry.video.thumbnailUrl.orEmpty() },
                            isShort = row.isShort || entry.isShort,
                        )
                    }
                },
        )
    }

    private suspend fun foldLookupsIntoFeed(found: List<Video>) {
        try {
            feed.updateEnrichedMetadata(found.mapNotNull { row -> feed.cachedVideo(row.id)?.withCheckLookup(row) })
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Log.w(TAG, "Could not write looked-up metadata to the feed: ${e.message}")
        }
    }

    private suspend fun lookUp(entry: SubscriptionNotifications.NewVideoEntry): SubscriptionPlayerLookup? =
        fetchSubscriptionPlayerMetadata(
            Video(
                id = entry.videoId,
                title = entry.videoTitle,
                channelName = entry.channelName,
                channelId = "",
                thumbnailUrl = entry.thumbnailUrl.orEmpty(),
                duration = 0,
                viewCount = 0,
                uploadDate = "",
                timestamp = 0L,
            ),
            LOOKUP_TIMEOUT_MS,
        )

    private suspend fun check(channel: ChannelSubscription): List<CheckedEntry> {
        val page =
            rss.fetch(channel.channelId).getOrElse { error ->
                Log.w(TAG, "Failed to check RSS for ${channel.channelName}: ${error.message}")
                return emptyList()
            }
        val latest = page.entries.firstOrNull() ?: return emptyList()
        if (channel.lastVideoId == latest.videoId) return emptyList()

        val linkedReelIds = page.entries.filter { it.isShort == true }.mapTo(HashSet()) { it.videoId }
        val reelIds =
            if (page.entries.all { it.isShort != null }) {
                linkedReelIds
            } else {
                linkedReelIds + reels.reelIds(channel.channelId).orEmpty()
            }
        feed.seedFromNotificationCheck(
            channelId = channel.channelId,
            channelName = page.channelName ?: channel.channelName,
            entries = page.entries,
            reelVideoIds = reelIds,
        )

        val newEntries = ChannelRssParser.newEntriesSince(page.entries, channel.lastVideoId, channel.lastCheckTime)
        if (ChannelRssParser.movesPointer(page.entries, channel.lastVideoId, newEntries)) {
            subscriptions.updateChannelLatestVideo(channel.channelId, latest.videoId)
        }
        return newEntries.map { video ->
            CheckedEntry(
                channelId = channel.channelId,
                belled = channel.isNotificationEnabled,
                isShort = video.videoId in reelIds,
                video =
                    SubscriptionNotifications.NewVideoEntry(
                        channelName = channel.channelName,
                        videoTitle = video.title,
                        videoId = video.videoId,
                        thumbnailUrl = video.thumbnailUrl,
                    ),
            )
        }
    }
}
