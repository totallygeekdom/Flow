package io.github.aedev.flow.shared

import io.github.aedev.flow.data.local.PrivacyGate
import io.github.aedev.flow.data.local.dao.WatchHistoryDao
import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.recommendation.music.MusicStatsStorage
import io.github.aedev.flow.data.stats.DayTimeSource
import io.github.aedev.flow.data.stats.DislikedVideo
import io.github.aedev.flow.data.stats.LedgerAction
import io.github.aedev.flow.data.stats.LedgerTime
import io.github.aedev.flow.data.stats.LinkedWatchTime
import io.github.aedev.flow.data.stats.RankedItem
import io.github.aedev.flow.data.stats.RecapAggregates
import io.github.aedev.flow.data.stats.RecapPeriod
import io.github.aedev.flow.data.stats.VideoStatsRecorder
import io.github.aedev.flow.data.stats.VideoStatsSnapshot
import io.github.aedev.flow.data.stats.ViewFormat
import io.github.aedev.flow.data.stats.timePerDay
import io.github.aedev.flow.shared.compat.Context
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.compat.YearMonth
import io.github.aedev.flow.shared.compat.synchronized
import io.github.aedev.flow.ui.screens.player.viewEventFor
import io.github.aedev.flow.ui.screens.player.watchSignalFor
import io.github.aedev.flow.ui.screens.player.watchedStep
import io.github.aedev.flow.ui.screens.recap.story.storyPages
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.TimeSource
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject

/** One row of a ranked list. [kind] is Android's RankedKind: CHANNEL, VIDEO or OTHER. */
data class SharedRecapRow(
    val id: String,
    val name: String,
    val count: Int,
    val durationMs: Long,
    val detail: String,
    val imageUrl: String,
    val kind: String,
)

/** A day and the time watched on it, "2026-12-23". */
data class SharedRecapDay(val date: String, val watchedMs: Long)

data class SharedRecap(
    val isEmpty: Boolean,
    val totalMs: Long,
    /** The period before this one, or -1 when there's nothing to compare with. */
    val previousTotalMs: Long,
    val views: Int,
    val sessions: Int,
    val activeDays: Int,
    val longestStreak: Int,
    val days: List<SharedRecapDay>,
    /** Counted views per hour, 0 to 23, and per weekday, Monday first. */
    val hourCounts: List<Int>,
    val weekdayCounts: List<Int>,
    val longViews: Int,
    val shortViews: Int,
    val liveViews: Int,
    val longMs: Long,
    val shortMs: Long,
    val liveMs: Long,
    val dislikes: Int,
    /** SponsorBlock category and the time it skipped, most first. */
    val sponsorByCategory: List<SharedRecapRow>,
    val topChannels: List<SharedRecapRow>,
    val topVideos: List<SharedRecapRow>,
    val topTopics: List<SharedRecapRow>,
    val newTopics: List<String>,
    val discoveredChannels: List<SharedRecapRow>,
    val skippedVideos: List<SharedRecapRow>,
    val skippedChannels: List<SharedRecapRow>,
    val likes: Int,
    val saves: Int,
    val downloads: Int,
    val notInterested: Int,
    val blocked: Int,
    val searches: Int,
    val topQueries: List<SharedRecapRow>,
    val sponsorSavedMs: Long,
    /** Time linked devices watched or listened in the period, which [totalMs] includes. */
    val otherDevicesMs: Long,
    /** Android's RecapInsight names. */
    val insights: List<String>,
    /** The story's pages in order, by Android's StoryPage names. */
    val story: List<String>,
)

/**
 * Android's recap for the Mac app: what the player reports goes into Android's video ledger, and
 * a period's numbers come from Android's `RecapAggregates`. Call it from the main thread.
 */
object FlowRecap {
    private val recapJson = Json { ignoreUnknownKeys = true }

    private class Session(
        val video: Video,
        val format: ViewFormat,
        var lastPositionMs: Long,
    ) {
        var maxPositionMs = lastPositionMs
        var durationMs = 0L
        var lastMark = TimeSource.Monotonic.markNow()
        var watchedMs = 0L
        var sentMs = 0L
        var viewSent = false
    }

    private var session: Session? = null
    /** The time shared with linked devices; null until [start]. */
    internal var linked: LinkedWatchTime? = null
        private set
    private var recorder: VideoStatsRecorder? = null
    private var shownFile: File? = null
    private const val MIN_ACTIVITY = 20
    private const val MIN_YEAR_ACTIVITY = 100
    private val history = WatchHistoryDao()

    /** The one recorder, which Home reads for its Watched chip too. */
    internal fun recorder(context: Context): VideoStatsRecorder =
        // Home asks from a background thread, the app from the main one; the files allow one only.
        synchronized(history) {
            recorder ?: VideoStatsRecorder(
                context,
                history,
                PrivacyGate(deepFlowActive = { FlowDeepFlow.isActive() }, watchHistoryPaused = { FlowDeepFlow.watchHistoryPaused() }),
            ).also { recorder = it }
        }

    /**
     * [watched] maps each video in watch history to its channel, so channels you already knew
     * don't count as discoveries the first time.
     */
    fun start(directory: String, watched: Map<String, String>) {
        history.replace(emptyList(), watched)
        shownFile = File(directory).resolve("recap_last_shown")
        val recorder = recorder(Context(File(directory)))
        linked = LinkedWatchTime(File(directory)) { recorder.snapshot() }
    }

    /** Where playback is, a couple of times a second or so. A new video ends the one before. */
    fun progress(
        videoId: String,
        title: String,
        channelName: String,
        channelId: String,
        channelAvatarUrl: String,
        isShort: Boolean,
        isLive: Boolean,
        positionMs: Long,
        durationMs: Long,
    ) {
        var current = session
        if (current == null || current.video.id != videoId) {
            current?.let { send(it, final = true) }
            val video = Video(
                id = videoId,
                title = title,
                channelName = channelName,
                channelId = channelId,
                thumbnailUrl = "",
                duration = (durationMs / 1000L).toInt(),
                viewCount = 0,
                uploadDate = "",
                channelThumbnailUrl = channelAvatarUrl,
                isShort = isShort,
            )
            val format = if (isLive) ViewFormat.LIVE else if (isShort) ViewFormat.SHORT else ViewFormat.LONG
            session = Session(video, format, positionMs).also { it.durationMs = durationMs }
            return
        }
        current.maxPositionMs = maxOf(current.maxPositionMs, positionMs)
        current.durationMs = maxOf(current.durationMs, durationMs)
        current.watchedMs +=
            watchedStep(current.lastMark.elapsedNow().inWholeMilliseconds, positionMs - current.lastPositionMs)
        current.lastMark = TimeSource.Monotonic.markNow()
        current.lastPositionMs = positionMs
    }

    /** Writes what the open video has earned so far, for when the app goes to the background. */
    fun checkpoint() {
        session?.let { send(it, final = false) }
    }

    /** Playback stopped or the app is closing. */
    fun finish() {
        session?.let { send(it, final = true) }
        session = null
    }

    private fun send(session: Session, final: Boolean) {
        val recorder = recorder ?: return
        val event = viewEventFor(
            video = session.video,
            format = session.format,
            watchedMs = session.watchedMs,
            signal = watchSignalFor(session.maxPositionMs, if (session.format == ViewFormat.LIVE) 0L else session.durationMs),
            unsentMs = session.watchedMs - session.sentMs,
            viewAlreadySent = session.viewSent,
            final = final,
        ) ?: return
        recorder.onView(event, session.video)
        session.sentMs = session.watchedMs
        if (event.counted) session.viewSent = true
    }

    /** [action] is a LedgerAction name, as Android records it: LIKE, SAVE, NOT_INTERESTED or BLOCK_CHANNEL. */
    fun action(action: String) {
        val kind = LedgerAction.entries.firstOrNull { it.name == action } ?: return
        recorder?.onAction(kind)
    }

    /** Takes back an [action] the viewer undid. */
    fun actionUndone(action: String) {
        val kind = LedgerAction.entries.firstOrNull { it.name == action } ?: return
        recorder?.onActionUndone(kind)
    }

    fun disliked(videoId: String, title: String, channelName: String, atMillis: Long) {
        recorder?.onDislike(DislikedVideo(videoId, title, channelName, atMillis))
    }

    /** Writes what's waiting to be saved, for when the app is about to quit. */
    fun flush() {
        val recorder = recorder ?: return
        runBlocking {
            withTimeoutOrNull(2_000) {
                // The last view is recorded on the recorder's own scope; let it get there.
                delay(200)
                recorder.awaitWrites()
            }
        }
    }

    /**
     * A master backup's `recap_stats.json` (Android's RecapBackup, video half only: no music on the
     * Mac yet), or null when there is nothing to save. Restoring replaces, so an empty ledger is
     * never written.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun backupJson(): String? {
        val snapshot = recorder?.snapshot()?.takeIf { it.months.isNotEmpty() } ?: return null
        val entry = buildJsonObject {
            put("version", JsonPrimitive(1))
            put("video", recapJson.encodeToJsonElement(VideoStatsSnapshot.serializer(), snapshot))
            linked?.let { put("ledger", JsonPrimitive(it.ledger())) }
        }
        return entry.toString()
    }

    /** Puts [json] back as the video ledger, replacing it. False if it holds no readable video half. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun restoreBackup(json: String): Boolean {
        val recorder = recorder ?: return false
        val snapshot =
            runCatching {
                val video = recapJson.parseToJsonElement(json).jsonObject["video"] as? JsonObject
                video?.let { recapJson.decodeFromJsonElement(VideoStatsSnapshot.serializer(), it) }
            }.getOrNull() ?: return false
        recorder.restore(snapshot)
        val ledger = (recapJson.parseToJsonElement(json).jsonObject["ledger"] as? JsonPrimitive)?.contentOrNull
        if (ledger != null) linked?.restoreLedger(ledger) else linked?.imported(snapshot)
        return true
    }

    /** Takes the video ledger back to empty, for undoing an import on a Mac that had none. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun clearBackup() {
        recorder?.restore(VideoStatsSnapshot())
        linked?.imported(VideoStatsSnapshot())
    }

    /** [query] is null when search history is off, so only the count is kept. */
    fun searched(query: String?) {
        recorder?.onSearch(query)
    }

    fun searchHistoryCleared() {
        recorder?.onSearchHistoryCleared()
    }

    fun sponsorSkipped(category: String, skippedMs: Long) {
        recorder?.onSponsorSkip(category, skippedMs)
    }

    /** The months with anything in them, "2026-12", newest first. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun months(): List<String> {
        val snapshot = recorder?.snapshot() ?: return emptyList()
        val others = linked?.otherDays().orEmpty().timePerDay().keys
        return RecapAggregates.availableMonths(snapshot, MusicStatsStorage.SerializableStats(), others).map(LedgerTime::monthKey)
    }

    /** [period] is a month "2026-12", a year "2026", or "" for all time. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun summary(period: String): SharedRecap? {
        val snapshot = recorder?.snapshot() ?: return null
        val span = when {
            period.isEmpty() -> RecapPeriod.AllTime
            period.length == 4 -> RecapPeriod.Year(period.toInt())
            else -> RecapPeriod.Month(YearMonth.parse(period))
        }
        val others = linked?.otherDays().orEmpty().timePerDay(DayTimeSource.ALL)
        val summary = RecapAggregates.summarize(span, snapshot, MusicStatsStorage.SerializableStats(), otherDays = others)
        val video = summary.video
        val activity = video.activity
        return SharedRecap(
            isEmpty = summary.isEmpty,
            totalMs = activity.totalMs,
            previousTotalMs = summary.previousTotalMs ?: -1L,
            views = video.views,
            sessions = video.sessions,
            activeDays = activity.activeDays,
            longestStreak = activity.longestStreak,
            days = activity.dayMs.entries.sortedBy { it.key }.map { SharedRecapDay(it.key.toString(), it.value) },
            hourCounts = activity.hourCounts,
            weekdayCounts = activity.weekdayCounts,
            longViews = video.formatViews[ViewFormat.LONG] ?: 0,
            shortViews = video.formatViews[ViewFormat.SHORT] ?: 0,
            liveViews = video.formatViews[ViewFormat.LIVE] ?: 0,
            longMs = video.formatMs[ViewFormat.LONG] ?: 0L,
            shortMs = video.formatMs[ViewFormat.SHORT] ?: 0L,
            liveMs = video.formatMs[ViewFormat.LIVE] ?: 0L,
            dislikes = video.dislikes.size,
            sponsorByCategory = video.sponsorSkippedMs.entries.sortedByDescending { it.value }
                .map { SharedRecapRow(it.key, it.key, 0, it.value, "", "", "OTHER") },
            topChannels = video.topChannels.map(::row),
            topVideos = video.topVideos.map(::row),
            topTopics = video.topTopics.map(::row),
            newTopics = video.newTopics,
            discoveredChannels = video.discoveredChannels.map(::row),
            skippedVideos = video.skippedVideos.map(::row),
            skippedChannels = video.skippedChannels.map(::row),
            likes = video.actions[LedgerAction.LIKE] ?: 0,
            saves = video.actions[LedgerAction.SAVE] ?: 0,
            downloads = video.actions[LedgerAction.DOWNLOAD] ?: 0,
            notInterested = video.actions[LedgerAction.NOT_INTERESTED] ?: 0,
            blocked = video.actions[LedgerAction.BLOCK_CHANNEL] ?: 0,
            searches = video.actions[LedgerAction.SEARCH] ?: 0,
            topQueries = video.topQueries.map(::row),
            sponsorSavedMs = video.sponsorSavedMs,
            otherDevicesMs = summary.otherDevicesMs,
            insights = summary.insights.map { it.name },
            story = storyPages(summary).map { it::class.simpleName.orEmpty() },
        )
    }

    /**
     * Android's RecapReadiness: the month, or in January the year, that just closed with enough in
     * it to offer, as "2026-11" or "2026". Null once it was opened or dismissed. [today] is a
     * parameter for the tests.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun readyPeriod(today: String? = null): String? {
        val recorder = recorder ?: return null
        val shown = shownFile?.takeIf { it.exists() }?.readText()
        val now = today?.let(YearMonth::parse) ?: YearMonth.now()
        if (now.monthValue == 1) {
            val year = now.year - 1
            val activity = (1..12).sumOf { recorder.monthViews(LedgerTime.monthKey(YearMonth.of(year, it))) }
            if (shown != year.toString() && activity >= MIN_YEAR_ACTIVITY) return year.toString()
        }
        val key = LedgerTime.monthKey(now.minusMonths(1))
        if (shown == key) return null
        return key.takeIf { recorder.monthViews(key) >= MIN_ACTIVITY }
    }

    /** The recap offered as [period] was opened or dismissed; it isn't offered again. */
    fun markShown(period: String) {
        shownFile?.writeText(period)
    }

    private fun row(item: RankedItem) =
        SharedRecapRow(item.id, item.name, item.count, item.durationMs, item.detail, item.imageUrl, item.kind.name)
}
