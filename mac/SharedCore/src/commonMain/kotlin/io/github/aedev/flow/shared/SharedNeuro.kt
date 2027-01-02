package io.github.aedev.flow.shared

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.recommendation.ContentVector
import io.github.aedev.flow.data.recommendation.TimeBucket
import io.github.aedev.flow.shared.compat.R
import io.github.aedev.flow.ui.screens.settings.taste.EngineDetails
import io.github.aedev.flow.ui.screens.settings.taste.tasteGroups
import io.github.aedev.flow.ui.screens.settings.taste.tastePicks
import io.github.aedev.flow.data.recommendation.BrainRevision
import io.github.aedev.flow.data.recommendation.FlowNeuroEngine
import io.github.aedev.flow.data.recommendation.NeuroTopicCatalog
import io.github.aedev.flow.data.recommendation.InteractionType
import io.github.aedev.flow.data.recommendation.NeuroDisplayForms
import io.github.aedev.flow.data.recommendation.NeuroScoring
import io.github.aedev.flow.shared.compat.Context
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.compat.InputStream
import io.github.aedev.flow.shared.compat.OutputStream
import kotlin.coroutines.cancellation.CancellationException
import kotlin.time.Clock
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

/**
 * Android's FlowNeuro recommendation engine, for the Mac app. Swift sees each function as
 * `async throws`. Calls are serialised through one mutex, so that a brain swap never
 * lands in the middle of another call.
 */
object SharedNeuro {
    private const val TASTE_MIN_SPECIFICITY = 0.3
    private const val TASTE_CHANNEL_COUNT = 10
    private const val TASTE_GROUP_COUNT = 8
    private const val TASTE_MATURE_INTERACTIONS = 250f
    private const val TASTE_BREADTH_TOPICS = 50f
    private const val QUICK_SEARCH_COUNT = 6
    private const val QUICK_SEARCH_MIN_SPECIFICITY = 0.5
    private val lock = Mutex()
    private var context: Context? = null

    /** The folder the first [start] gave, which every later one shares. */
    internal var directory: String? = null
        private set

    /** Loads the brain kept under [directory]. Call once, before anything else. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun start(directory: String): Unit =
        lock.withLock {
            if (context != null) return@withLock
            val ctx = Context(File(directory))
            FlowNeuroEngine.initialize(ctx)
            FlowNeuroEngine.getInstance(ctx).aiListMatcher = FlowAiList::matcher
            context = ctx
            this.directory = directory
        }

    /** Writes what is still waiting to be saved, before a profile is copied or the app relaunches as another. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun awaitWrites(): Unit =
        lock.withLock { context?.let { FlowNeuroEngine.getInstance(it).awaitWrites() } }

    /** [candidates]' ids, best first, as Android's Home ranks them. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun rank(candidates: List<SharedVideo>, subscribedChannelIds: List<String>): List<String> =
        lock.withLock { FlowNeuroEngine.rank(candidates.map(::androidVideo), subscribedChannelIds.toSet()).map { it.id } }

    /** Learns from what the viewer did with [video]; [percentWatched] is a share from 0 to 1,
     * as Android's player and Shorts pass it, despite the name. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun record(video: SharedVideo, interaction: SharedInteraction, percentWatched: Float, description: String): Unit =
        lock.withLock { FlowNeuroEngine.onVideoInteraction(androidVideo(video, description), interaction.type, percentWatched) }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun notInterested(video: SharedVideo): SharedRevision =
        lock.withLock { SharedRevision(FlowNeuroEngine.markNotInterested(androidVideo(video))) }

    /** Android's "Mark as repetitive": rests the card's subject. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun repetitive(video: SharedVideo): SharedRevision =
        lock.withLock {
            val marked = FlowNeuroEngine.markRepetitive(requireContext(), androidVideo(video))
            SharedRevision(marked.revision, marked.subject)
        }

    /** [record] for an action the viewer can take back. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun recordRevertible(video: SharedVideo, interaction: SharedInteraction, percentWatched: Float): SharedRevision =
        lock.withLock {
            SharedRevision(FlowNeuroEngine.onVideoInteraction(androidVideo(video), interaction.type, percentWatched))
        }

    /** Undo: takes back what one action taught, keeping whatever was learned since. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun revert(revision: SharedRevision) {
        val change = revision.revision ?: return
        lock.withLock { FlowNeuroEngine.revert(requireContext(), change) }
    }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun subscriptionChanged(channelId: String, channelName: String, subscribed: Boolean): Unit =
        lock.withLock { FlowNeuroEngine.onChannelSubscriptionChanged(requireContext(), channelId, channelName, subscribed) }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun searched(query: String): Unit = lock.withLock { FlowNeuroEngine.onSearchQuery(requireContext(), query) }

    /** Searches that would find more of what the viewer likes, for filling Home. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun discoveryQueries(): List<String> = lock.withLock { FlowNeuroEngine.generateDiscoveryQueries() }

    /**
     * The interests Android's Your taste lists as learned, strongest first: its `tasteTopics`. Home's
     * chips are stricter, and can be none at all for a viewer with many small interests.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun interests(): List<String> =
        lock.withLock {
            val brain = FlowNeuroEngine.getBrainSnapshot()
            val picks = FlowNeuroEngine.pickKeys(brain)
            brain.interests.topics.entries
                .filter { it.value > 0.0 && it.key !in brain.blockedTopics && NeuroScoring.stripDomainTag(it.key) !in picks }
                .filter { FlowNeuroEngine.specificity(it.key) >= TASTE_MIN_SPECIFICITY }
                .sortedByDescending { it.value }
                .map { NeuroDisplayForms.label(brain.displayForms, it.key) }
        }

    /** What Android's "Interests & blocked topics" shows: the interests you picked and the topics you blocked. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun topicPreferences(): SharedTopicPreferences =
        lock.withLock {
            SharedTopicPreferences(FlowNeuroEngine.getPreferredTopics().toList(), FlowNeuroEngine.getBlockedTopics().sorted())
        }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun setInterest(topic: String, followed: Boolean): Unit =
        lock.withLock {
            val name = topic.trim()
            if (name.isEmpty()) return@withLock
            if (followed) {
                FlowNeuroEngine.addPreferredTopic(requireContext(), name)
            } else {
                FlowNeuroEngine.removePreferredTopic(requireContext(), name)
            }
        }

    /** Blocked topics are matched without case, so they are stored lowercased, as on Android. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun setTopicBlocked(topic: String, blocked: Boolean): Unit =
        lock.withLock {
            if (!blocked) return@withLock FlowNeuroEngine.removeBlockedTopic(requireContext(), topic)
            val name = topic.trim().lowercase()
            if (name.isNotEmpty()) FlowNeuroEngine.addBlockedTopic(requireContext(), name)
        }

    /** Removes what was learned under [keys]; unlike a block, watching the topic again teaches it again. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun forgetTopics(keys: List<String>): Unit = lock.withLock { FlowNeuroEngine.forgetTopics(requireContext(), keys) }

    /**
     * Everything Android's Your taste shows from the video engine, worked out as its
     * TasteViewModel does.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun tasteDetails(blockedChannelIds: List<String>): SharedTasteDetails =
        lock.withLock {
            val brain = FlowNeuroEngine.getSavedBrainSnapshot()
            val persona = FlowNeuroEngine.getPersona(brain)
            val picked = FlowNeuroEngine.pickKeys(brain)
            val clusters = runCatching { FlowNeuroEngine.interestClusters(brain) }.getOrDefault(emptyList())
            val engine = EngineDetails.of(brain)
            fun groups(count: Int) =
                tasteGroups(brain, clusters, picked, FlowNeuroEngine::specificity, count).map { group ->
                    SharedTasteGroup(
                        group.id, group.label, group.share, group.evidence,
                        group.members.map { SharedTasteTopic(it.id, it.label, it.evidence, listOf(it.id) + it.standsFor) },
                        group.keys,
                    )
                }
            SharedTasteDetails(
                personaTitle = R.text(persona.titleRes),
                personaDescription = R.text(persona.descriptionRes),
                personaIcon = persona.icon,
                maturity = (brain.totalInteractions / TASTE_MATURE_INTERACTIONS).coerceIn(0f, 1f),
                profile = traits(brain.globalVector),
                now = traits(brain.timeVectors[TimeBucket.current()] ?: ContentVector()),
                picks =
                    tastePicks(brain, FlowNeuroEngine.pickKeysByLabel(brain))
                        .map { SharedTasteTopic(it.id, it.label, it.evidence) },
                groups = groups(TASTE_GROUP_COUNT),
                allGroups = groups(Int.MAX_VALUE),
                channelsFavoured =
                    brain.channelScores.entries
                        .filter { it.key !in brain.blockedChannels && it.key !in blockedChannelIds }
                        .sortedByDescending { it.value }
                        .take(TASTE_CHANNEL_COUNT)
                        .map { SharedTasteChannel(it.key, "", it.value) },
                interactions = engine.interactions,
                topics = engine.topics,
                channels = engine.channels,
                history = engine.history,
                feedMemory = engine.feedMemory,
                suppressed = engine.suppressed,
                shortsSeen = engine.shortsSeen,
                recentQueries = engine.recentQueries,
                starterSearches = engine.starters,
            )
        }

    /** The searches Discover channels offers: your picks, then what you watch most. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun channelSearches(): List<String> =
        lock.withLock {
            val brain = FlowNeuroEngine.getBrainSnapshot()
            (brain.preferredTopics + brain.globalVector.topics.entries.sortedByDescending { it.value }.map { it.key })
                .filterNot { it in brain.blockedTopics || FlowNeuroEngine.specificity(it) < QUICK_SEARCH_MIN_SPECIFICITY }
                .distinct()
                .take(QUICK_SEARCH_COUNT)
        }

    /** The radar's five traits in Android's order: pacing, complexity, duration, live, breadth. */
    private fun traits(vector: ContentVector): List<Float> =
        listOf(
            vector.pacing.toFloat(),
            vector.complexity.toFloat(),
            vector.duration.toFloat(),
            vector.isLive.toFloat(),
            (vector.topics.size / TASTE_BREADTH_TOPICS).coerceIn(0f, 1f),
        )

    /** The categories of topics the Interests page offers. */
    val topicCatalog: List<SharedTopicCategory> =
        NeuroTopicCatalog.TOPIC_CATEGORIES.map { SharedTopicCategory(it.name, it.topics) }

    /** Whether Android would open its first-run setup: nothing picked and hardly anything learned yet. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun needsOnboarding(): Boolean = lock.withLock { FlowNeuroEngine.needsOnboarding() }

    /** The end of first-run setup. [topics] are in the order picked, which decides their weight. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun completeOnboarding(topics: List<String>): Unit =
        lock.withLock { FlowNeuroEngine.completeOnboarding(requireContext(), LinkedHashSet(topics)) }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun totalInteractions(): Int = lock.withLock { FlowNeuroEngine.getBrainSnapshot().totalInteractions }

    @Throws(Throwable::class, CancellationException::class)
    suspend fun reset(): Unit = lock.withLock { FlowNeuroEngine.resetBrain() }

    /**
     * Replaces the brain with one exported by Android (engine_brain.json in a master backup).
     * Returns false, leaving the brain as it was, when [json] isn't a readable brain.
     *
     * The brain's own blocked channels are left out: the Mac keeps that list in its library, and
     * unblocking a channel there couldn't take it out of the brain.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun importBrain(json: String): Boolean =
        lock.withLock {
            val brain = parseObject(json) ?: return@withLock false
            FlowNeuroEngine.importBrainFromStream(InputStream(JsonObject(brain - "blockedChannels").toString()))
        }

    /** The brain in Android's export format. */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun exportBrain(): String =
        lock.withLock {
            val out = OutputStream()
            check(FlowNeuroEngine.exportBrainToStream(out)) { "export failed" }
            out.text()
        }

    /**
     * Adds what the Mac's earlier Swift recommendation engine had learned ([json], its brain.json).
     * Only gaps are filled: wherever this brain already has a value it stays, because both engines
     * learned the same events while they ran side by side. Returns false, changing nothing, if
     * [json] isn't readable. Running it again changes nothing.
     */
    @Throws(Throwable::class, CancellationException::class)
    suspend fun adoptSwiftBrain(json: String): Boolean =
        lock.withLock {
            val old = parseObject(json) ?: return@withLock false
            val out = OutputStream()
            check(FlowNeuroEngine.exportBrainToStream(out)) { "export failed" }
            val current = parseObject(out.text()) ?: error("export wasn't readable")
            val merged = SwiftBrain.merge(current, old, Clock.System.now().toEpochMilliseconds()) ?: return@withLock false
            // afterSync re-reads the Swift engine's words the way Android spells its keys.
            FlowNeuroEngine.getInstance(requireContext()).importBrainFromStream(InputStream(merged.toString()), afterSync = true)
        }

    private fun parseObject(json: String): JsonObject? =
        try {
            Json.parseToJsonElement(json) as? JsonObject
        } catch (_: SerializationException) {
            null
        }

    private fun requireContext(): Context = context ?: error("SharedNeuro.start wasn't called")
}

/** One change to the brain, kept so Undo can take it back. [subject] is what "repetitive" rested. */
class SharedRevision internal constructor(
    internal val revision: BrainRevision?,
    val subject: String? = null,
)

/** A channel in Your taste; [name] is empty when only the id is known. [score] is from 0 to 1. */
class SharedTasteChannel(val id: String, val name: String, val score: Double)

/** A learned interest or a pick; [evidence] counts the watches, likes and searches behind it. */
/** [forgets] is what removing the topic forgets: it and the words only it stands for. */
class SharedTasteTopic(val id: String, val label: String, val evidence: Int, val forgets: List<String> = emptyList())

/** Interests that go together; [share] is its weight against the strongest group, 0..1. */
class SharedTasteGroup(
    val id: String,
    val label: String,
    val share: Float,
    val evidence: Int,
    val members: List<SharedTasteTopic>,
    /** Everything removing the group forgets. */
    val keys: List<String> = emptyList(),
)

class SharedTasteDetails(
    val personaTitle: String,
    val personaDescription: String,
    val personaIcon: String,
    val maturity: Float,
    val profile: List<Float>,
    val now: List<Float>,
    val picks: List<SharedTasteTopic>,
    val groups: List<SharedTasteGroup>,
    /** Android's "All interests": every group, not only the strongest. */
    val allGroups: List<SharedTasteGroup>,
    val channelsFavoured: List<SharedTasteChannel>,
    val interactions: Int,
    val topics: Int,
    val channels: Int,
    val history: Int,
    val feedMemory: Int,
    val suppressed: Int,
    val shortsSeen: Int,
    val recentQueries: List<String>,
    val starterSearches: List<String>,
)

class SharedTopicPreferences(val interests: List<String>, val blocked: List<String>)

class SharedTopicCategory(val name: String, val topics: List<String>)

enum class SharedInteraction(internal val type: InteractionType) {
    CLICK(InteractionType.CLICK),
    LIKED(InteractionType.LIKED),
    WATCHED(InteractionType.WATCHED),
    SKIPPED(InteractionType.SKIPPED),
    DISLIKED(InteractionType.DISLIKED),
    SAVED(InteractionType.SAVED),
}

internal fun androidVideo(video: SharedVideo, description: String = "") =
    Video(
        id = video.id,
        title = video.title,
        channelName = video.channelName,
        channelId = video.channelId,
        thumbnailUrl = video.thumbnailUrl,
        duration = video.durationSeconds,
        viewCount = video.viewCount,
        uploadDate = video.uploadDate,
        description = description,
        isShort = video.isShort,
        isLive = video.isLive,
    )
