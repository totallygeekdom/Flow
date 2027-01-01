import org.jetbrains.kotlin.gradle.plugin.mpp.apple.XCFramework

// Flow's shared core for the Mac app.
//
// Instead of copying the Android app's Kotlin, this build reads the Android
// files where they live (app/src/main/java) at build time. A YouTube fix merged
// from upstream reaches the Mac on the next build, with no porting.
//
// On the way in, each file goes through a portability step (the
// `portableAndroidSources` task):
//   1. Per-file text patches from patches/<path>.patch swap Java-only calls the
//      compat layer can't cover, or cut code the Mac can't build yet. They're written
//      against upstream's text.
//   2. Java imports are pointed at small stand-ins in io.github.aedev.flow.shared.compat
//      (Base64, URLDecoder, Log, Locale, IOException...), see `compatImports`.
// Files that are mostly Java- or Android-only get a hand-written twin instead.

plugins {
    kotlin("multiplatform") version "2.4.10"
    kotlin("plugin.serialization") version "2.4.10"
}

val androidSources = rootDir.resolve("../../app/src/main/java")

/** FlowNeuro (phase 3), the recommendation logic. SharedNeuro is its Swift-facing facade. */
val flowNeuroFiles = listOf(
    "io/github/aedev/flow/data/recommendation/Neuro*.kt",
    "io/github/aedev/flow/data/recommendation/InterestChips.kt",
    "io/github/aedev/flow/data/recommendation/BrainRevert.kt",
    "io/github/aedev/flow/data/recommendation/RankTrace.kt",
    "io/github/aedev/flow/data/recommendation/ChannelMemory.kt",
    "io/github/aedev/flow/data/recommendation/GraphSeedSelector.kt",
    "io/github/aedev/flow/data/recommendation/FlowNeuroEngine.kt",
    "io/github/aedev/flow/data/recommendation/FeedExclusions.kt",
    "io/github/aedev/flow/data/recommendation/NeighbourChannels.kt",
    "io/github/aedev/flow/data/recommendation/ShortsSeedSelector.kt",
    "io/github/aedev/flow/data/recommendation/FeedImpressionLedger.kt",
    "io/github/aedev/flow/data/recommendation/ChannelMatch.kt",
    "io/github/aedev/flow/data/contentfilter/aislist/AiListMatcher.kt",
    "io/github/aedev/flow/data/contentfilter/aislist/AiListFormats.kt",
    "io/github/aedev/flow/data/contentfilter/aislist/AiHandle.kt",
    "io/github/aedev/flow/data/contentfilter/aislist/ChannelHandleIndex.kt",
    "io/github/aedev/flow/data/contentfilter/aislist/AiListSource.kt",
    "io/github/aedev/flow/data/contentfilter/aislist/AiListEnvelope.kt",
    "io/github/aedev/flow/data/contentfilter/aislist/AiListUpdater.kt",
    "io/github/aedev/flow/data/contentfilter/aislist/AiListStore.kt",
    "io/github/aedev/flow/data/contentfilter/aislist/AiHideTally.kt",
    "io/github/aedev/flow/data/images/ImageSizeSteps.kt",
    "io/github/aedev/flow/data/music/model/**",
    "io/github/aedev/flow/data/images/MusicArtwork.kt",
    "io/github/aedev/flow/utils/SearchFolding.kt",
)

/**
 * Android's Subscriptions screen minus the drawing: the feed and its refreshes, the ViewModel,
 * sorting, filters, pins and groups. FlowSubscriptions is the Swift-facing facade.
 */
val subscriptionFiles = listOf(
    "ChannelCollabIndex", "ChannelRssFeed", "ChannelRssParser", "ChannelUploadsClient", "LookedUpRows",
    "StreamedUploadDate", "SubscriptionAllScope", "SubscriptionFeedMerger", "SubscriptionFeedRepository",
    "SubscriptionFeedTimestamps", "SubscriptionFeedWrite", "SubscriptionLengthTopUp", "SubscriptionNewUploads",
    "SubscriptionPlayerMetadata", "SubscriptionPosts", "SubscriptionPostsRepository", "SubscriptionReelVerdicts",
    "SubscriptionRefreshPlanner", "SubscriptionWatchedVideos",
).map { "io/github/aedev/flow/data/subscriptions/$it.kt" } + listOf(
    "SubscriptionArrivals", "SubscriptionDurationEnricher", "SubscriptionEnrichmentPolicy", "SubscriptionFailureReport",
    "SubscriptionFeedFilter", "SubscriptionFeedPresenter", "SubscriptionGroupEditor", "SubscriptionGroupEdits",
    "SubscriptionGroupSelection", "SubscriptionPins", "SubscriptionsSorting", "SubscriptionsUiState",
    "SubscriptionsViewModel",
).map { "io/github/aedev/flow/ui/screens/subscriptions/$it.kt" } + listOf(
    "io/github/aedev/flow/data/innertube/RssSubscriptionService.kt",
    "io/github/aedev/flow/data/local/NotificationRepository.kt",
    "io/github/aedev/flow/data/local/entity/NotificationEntity.kt",
    "io/github/aedev/flow/notification/NewVideoKind.kt",
    "io/github/aedev/flow/notification/SubscriptionCheckPlan.kt",
    "io/github/aedev/flow/notification/SubscriptionInbox.kt",
    "io/github/aedev/flow/notification/SubscriptionNotificationPolicy.kt",
    "io/github/aedev/flow/data/innertube/SubscriptionSweepFeed.kt",
    "io/github/aedev/flow/data/shorts/ChannelReelIndex.kt",
    "io/github/aedev/flow/data/shorts/ShortsFeedOrdering.kt",
    "io/github/aedev/flow/data/community/PostAge.kt",
    "io/github/aedev/flow/data/backup/NewPipeSubscriptionCodec.kt",
    "io/github/aedev/flow/data/engagement/FeedInvalidationBus.kt",
    "io/github/aedev/flow/data/engagement/HiddenPositions.kt",
    "io/github/aedev/flow/data/local/WatchedThreshold.kt",
    "io/github/aedev/flow/data/local/entity/CacheEntities.kt",
    "io/github/aedev/flow/data/local/entity/SubscriptionGroupEntity.kt",
    "io/github/aedev/flow/data/model/SubscriptionGroup.kt",
    "io/github/aedev/flow/player/stream/PlayabilityVerdict.kt",
    "io/github/aedev/flow/player/quality/LiveQualitySelection.kt",
)

/** The video queue: what plays next and what the queue panel shows. SharedQueue is its Swift-facing facade. */
val queueFiles = listOf(
    "io/github/aedev/flow/player/PlaybackQueueController.kt",
    "io/github/aedev/flow/player/PlaylistQueueOrder.kt",
    "io/github/aedev/flow/ui/screens/player/state/PlayerNavigationHistory.kt",
    "io/github/aedev/flow/ui/screens/player/state/QueueDockState.kt",
)

/** SponsorBlock: what to skip, mute or announce. SharedSponsorBlock is its Swift-facing facade. */
val sponsorBlockFiles = listOf(
    "io/github/aedev/flow/data/model/SponsorBlockSegment.kt",
    "io/github/aedev/flow/data/model/SponsorBlockCategories.kt",
    "io/github/aedev/flow/player/sponsorblock/*.kt",
    "io/github/aedev/flow/ui/components/videoplayer/overlay/SponsorBlockSkipPolicy.kt",
)

/** The seek bar's preview pictures: YouTube's storyboard sheets. SharedStoryboard is the facade. */
val storyboardFiles = listOf(
    "io/github/aedev/flow/player/stream/StoryboardSpec.kt",
    "io/github/aedev/flow/ui/components/videoplayer/controls/SeekStripFrame.kt",
)

/** Downloads: which streams a download offers and picks, file names and retry waits. SharedDownloads is the facade. */
val downloadFiles = listOf(
    "io/github/aedev/flow/data/video/DownloadStreamPolicy.kt",
    "io/github/aedev/flow/data/video/storage/DownloadNaming.kt",
    "io/github/aedev/flow/data/video/downloader/work/DownloadWaits.kt",
    "io/github/aedev/flow/data/video/downloader/work/DownloadQueue.kt",
    "io/github/aedev/flow/player/stream/AudioVariantPolicy.kt",
    "io/github/aedev/flow/player/audio/LoudnessGain.kt",
    "io/github/aedev/flow/data/audio/eq/EqModels.kt",
    "io/github/aedev/flow/data/audio/eq/EqLimits.kt",
    "io/github/aedev/flow/data/audio/eq/EqFilterMath.kt",
    "io/github/aedev/flow/data/audio/eq/BuiltInEqPresets.kt",
    "io/github/aedev/flow/data/audio/eq/EqStateOps.kt",
    "io/github/aedev/flow/player/stream/VideoCodecUtils.kt",
    "io/github/aedev/flow/ui/components/shared/DownloadSheetChoices.kt",
)

/** Android's channel page: which tabs show, how one pages and what the watched filter keeps. */
// Playlist pages: Android's sort orders and the playlist file other Flows can import.
val playlistFiles =
    listOf(
        "data/playlist/PlaylistFile.kt",
        "ui/components/library/PlaylistSorting.kt",
    ).map { "io/github/aedev/flow/$it" }

// Notes: the times a note mentions.
val noteFiles =
    listOf("data/notes/NoteMoments.kt", "utils/Timestamps.kt").map { "io/github/aedev/flow/$it" }

// Recap: Android's video ledger, what writes it and how it is added up.
val recapFiles =
    listOf(
        "data/stats/LedgerTime.kt",
        "data/stats/MonthlyLedgerStore.kt",
        "data/stats/RecapAggregates.kt",
        "data/stats/RecapModels.kt",
        "data/stats/VideoStatsLedgerOps.kt",
        "data/stats/VideoStatsModels.kt",
        "data/stats/VideoStatsRecorder.kt",
        "ui/screens/player/WatchSessionTracker.kt",
        "ui/screens/recap/story/StoryPage.kt",
    ).map { "io/github/aedev/flow/$it" }

// Local files: how Android hides, filters, sorts and groups them.
val localMediaFiles =
    listOf(
        "data/localmedia/LocalMediaIds.kt",
        "data/localmedia/LocalMediaItem.kt",
        "data/localmedia/LocalMediaPreferences.kt",
        "data/localmedia/LocalMediaVisibility.kt",
        "ui/screens/library/LocalMediaFilters.kt",
    ).map { "io/github/aedev/flow/$it" }

val channelFiles = listOf(
    "io/github/aedev/flow/data/paging/FeedTabPagingSource.kt",
    "io/github/aedev/flow/data/paging/FeedWatchState.kt",
    "io/github/aedev/flow/ui/screens/channel/ChannelScreenTab.kt",
    "io/github/aedev/flow/ui/screens/channel/SectionTarget.kt",
)
/** Android's search: its filters, one page's rules and the history entries. FlowSearch is the Swift side. */
val searchFiles = listOf(
    "io/github/aedev/flow/data/local/SearchFilter.kt",
    "io/github/aedev/flow/data/local/SearchHistoryCodec.kt",
    "io/github/aedev/flow/data/local/SearchHistoryEntries.kt",
    "io/github/aedev/flow/data/model/ContentDeduplication.kt",
    "io/github/aedev/flow/data/paging/SearchFilterMapping.kt",
    "io/github/aedev/flow/data/paging/SearchMusicFallback.kt",
    "io/github/aedev/flow/data/paging/SearchPagingSource.kt",
    "io/github/aedev/flow/data/paging/SearchResultItem.kt",
    "io/github/aedev/flow/data/paging/SearchWatchState.kt",
    "io/github/aedev/flow/data/search/SearchSuggestionsRepository.kt",
    "io/github/aedev/flow/ui/components/search/SearchHistoryMatching.kt",
    "io/github/aedev/flow/ui/components/search/SearchSuggestionPolicy.kt",
)
/** The frame-step buttons' arithmetic. SharedFrameStep is the facade. */
val frameStepFiles = listOf(
    "io/github/aedev/flow/player/FrameStepPolicy.kt",
)

// Captions: which tracks Android offers, which it opens on and what it shows from them. FlowCaptions is the facade.
val captionFiles =
    listOf(
        "player/stream/ResolvedCaption.kt",
        "player/stream/CaptionUrlFallback.kt",
        "player/subtitle/SubtitleChoice.kt",
        "player/subtitle/AudioCaptions.kt",
        "player/subtitle/RollingCaptionText.kt",
        "data/video/downloader/subtitle/SrtText.kt",
    ).map { "io/github/aedev/flow/$it" }

// DeArrow: what Android asks, how it reads the answer and what a card then shows. FlowDeArrow is the facade.
val deArrowFiles =
    listOf(
        "data/model/DeArrowContent.kt",
        "data/repository/DeArrowBrandingPolicy.kt",
        "data/repository/DeArrowRepository.kt",
        "data/repository/SharedLookups.kt",
        "ui/components/shared/card/CardThumbnailPolicy.kt",
    ).map { "io/github/aedev/flow/$it" }

// The transcript: Android's reading of a caption track, its chapter headings and track choice.
val transcriptFiles =
    listOf(
        "data/transcript/VideoTranscript.kt",
        "player/renderer/subtitle/Srv3Document.kt",
        "player/stream/CaptionTrackResolver.kt",
        "ui/components/videoplayer/sheet/TranscriptItems.kt",
        "ui/components/videoplayer/sheet/TranscriptText.kt",
        "ui/screens/player/state/TranscriptTrackChoice.kt",
    ).map { "io/github/aedev/flow/$it" }

// Live chat and chat replay: Android's polling, pacing and reading of the messages.
val liveChatFiles =
    listOf(
        "data/model/LiveChatMessage.kt",
        "data/repository/LiveChatRepository.kt",
        "ui/screens/player/LiveChatController.kt",
        "ui/screens/player/ChatReplayController.kt",
        "ui/screens/player/ChatReplayTimeline.kt",
    ).map { "io/github/aedev/flow/$it" }

// The Shorts feed: Android's four lanes, their quotas and what each asks YouTube for.
val shortsFeedFiles =
    listOf(
        "data/shorts/feed/*.kt",
        "data/shorts/ShortsFeedRepository.kt",
        "data/shorts/ChannelShortsFeed.kt",
        "data/shorts/queue/ShortsQueueLoader.kt",
        "data/shorts/queue/SubscriptionDeepShortsLoader.kt",
        "data/model/ShortVideo.kt",
    ).map { "io/github/aedev/flow/$it" }

// Casting: what a DLNA renderer is told and which of this device's addresses it gets.
// The network code around it is in twins/player/dlna; FlowCast is the facade.
val castFiles =
    listOf(
        "player/dlna/DlnaDevice.kt",
        "player/dlna/CastXml.kt",
        "player/dlna/CastNetwork.kt",
        "player/dlna/CastPlaylists.kt",
        "player/dlna/CastStreamVariant.kt",
        "utils/LanAddress.kt",
    ).map { "io/github/aedev/flow/$it" }

/** Android files the Mac builds, relative to app/src/main/java. */
val sharedFiles = listOf(
    "io/github/aedev/flow/innertube/**",
    "io/github/aedev/flow/data/model/Models.kt",
    "io/github/aedev/flow/data/model/RichText.kt",
    "io/github/aedev/flow/data/model/PlaylistInfo.kt",
    "io/github/aedev/flow/data/model/WatchRelatedPage.kt",
    "io/github/aedev/flow/data/images/ThumbnailTierPolicy.kt",
    "io/github/aedev/flow/data/images/YouTubeThumbnail.kt",
    "io/github/aedev/flow/data/images/DrawnSizeImage.kt",
    "io/github/aedev/flow/data/local/ThumbnailQuality.kt",
    "io/github/aedev/flow/utils/ThumbnailUrlResolver.kt",
    "io/github/aedev/flow/utils/YouTubeLink.kt",
    "io/github/aedev/flow/utils/AvatarImageIdentity.kt",
    "io/github/aedev/flow/utils/ExpiringLruCache.kt",
    "io/github/aedev/flow/utils/relativedate/**",
    "io/github/aedev/flow/utils/protobuf/**",
    "io/github/aedev/flow/player/sabr/proto/ProtobufReader.kt",
    // What FlowPlayer's fallbacks between clients decide with.
    "io/github/aedev/flow/player/stream/PlayabilityVerdict.kt",
    "io/github/aedev/flow/player/stream/LiveDetectionRules.kt",
    "io/github/aedev/flow/player/stream/UpcomingPremiereProbe.kt",
    "io/github/aedev/flow/player/error/StreamDenialClassifier.kt",
    "io/github/aedev/flow/data/profile/StoreScope.kt",
    // Android's Home mixing: pure Kotlin, so the Mac builds the same page.
    "io/github/aedev/flow/ui/screens/home/HomeFeedMixer.kt",
    "io/github/aedev/flow/ui/screens/home/HomeFeedRanking.kt",
    "io/github/aedev/flow/ui/screens/home/HomeFeedFilters.kt",
    "io/github/aedev/flow/ui/screens/home/HomeFeedAssembly.kt",
    "io/github/aedev/flow/ui/screens/home/HomeLaneMix.kt",
    "io/github/aedev/flow/ui/screens/home/HomeSubjectSpacing.kt",
    "io/github/aedev/flow/ui/screens/home/HomeFeedGraphCandidates.kt",
    "io/github/aedev/flow/ui/screens/home/HomeSearchPages.kt",
    "io/github/aedev/flow/ui/screens/home/HomeFirstRound.kt",
    "io/github/aedev/flow/ui/screens/home/HomeCardOrigin.kt",
    // Android's Home loader itself; what it reads from Room and DataStore comes from twins/home.
    "io/github/aedev/flow/ui/screens/home/HomeFeedLoader.kt",
    "io/github/aedev/flow/ui/screens/home/HomeFeedSession.kt",
    "io/github/aedev/flow/ui/screens/home/HomeFeedSources.kt",
    "io/github/aedev/flow/ui/screens/home/HomeWave2Discovery.kt",
    "io/github/aedev/flow/ui/screens/home/HomeLateMerges.kt",
    "io/github/aedev/flow/ui/screens/home/HomeLoadMore.kt",
    "io/github/aedev/flow/ui/screens/home/HomeLoadMorePages.kt",
    "io/github/aedev/flow/ui/screens/home/HomeLoadMoreSources.kt",
    "io/github/aedev/flow/ui/screens/home/HomeLoadMorePolicy.kt",
    "io/github/aedev/flow/ui/screens/home/HomePagination.kt",
    "io/github/aedev/flow/ui/screens/home/HomeSubscriptionScope.kt",
    "io/github/aedev/flow/ui/screens/home/HomeHistoryFilterResult.kt",
    "io/github/aedev/flow/ui/screens/home/HomeRelatedLaneMetrics.kt",
    "io/github/aedev/flow/ui/screens/home/HomeUiState.kt",
    "io/github/aedev/flow/ui/screens/home/HomeFeedCache.kt",
    "io/github/aedev/flow/ui/screens/home/HomeChannelEnricher.kt",
    "io/github/aedev/flow/ui/screens/home/HomeChannelEnrichment.kt",
    "io/github/aedev/flow/ui/screens/home/HomeRestedSearches.kt",
    "io/github/aedev/flow/ui/screens/home/HomeSeenCards.kt",
    "io/github/aedev/flow/ui/screens/home/HomeLaneYieldRecorder.kt",
    "io/github/aedev/flow/ui/screens/home/HomeCacheCandidates.kt",
    "io/github/aedev/flow/ui/screens/home/HomeLiveYield.kt",
    "io/github/aedev/flow/ui/screens/home/HomeChannelMemoryLane.kt",
    "io/github/aedev/flow/ui/screens/home/HomeColdStart.kt",
    "io/github/aedev/flow/data/model/CollaborationSignals.kt",
    "io/github/aedev/flow/data/subscriptions/ChannelUploadsClient.kt",
    "io/github/aedev/flow/data/subscriptions/HomeSubscriptionUploads.kt",
    "io/github/aedev/flow/data/recommendation/ChannelMemoryRepository.kt",
    "io/github/aedev/flow/data/recommendation/NeighbourChannelsRepository.kt",
    "io/github/aedev/flow/data/feed/FeedPrefetchQueue.kt",
    "io/github/aedev/flow/data/local/ContinueWatchingRule.kt",
    "io/github/aedev/flow/data/local/WatchedThreshold.kt",
    "io/github/aedev/flow/utils/LocaleCatalogs.kt",
    "io/github/aedev/flow/ui/screens/home/chips/HomeChip.kt",
    "io/github/aedev/flow/ui/screens/home/chips/HomeChipPolicies.kt",
    "io/github/aedev/flow/ui/screens/home/chips/HomeChipFeeds.kt",
) + listOf(
    "io/github/aedev/flow/data/wellbeing/DailyLimitPolicy.kt",
    // Your taste: which interests Android lists, how it groups them, and its engine counts.
    "io/github/aedev/flow/ui/screens/settings/taste/TasteTopics.kt",
    "io/github/aedev/flow/ui/screens/settings/taste/EngineDetails.kt",
    "io/github/aedev/flow/innertube/models/YouTubeContentLanguages.kt",
) + flowNeuroFiles + queueFiles + sponsorBlockFiles + storyboardFiles + searchFiles + channelFiles + playlistFiles + noteFiles + recapFiles + localMediaFiles + downloadFiles + deArrowFiles + captionFiles + transcriptFiles + liveChatFiles + shortsFeedFiles + frameStepFiles + castFiles + subscriptionFiles


/**
 * Files inside `sharedFiles` that don't build for the Mac yet: they use Android or
 * Java-only APIs, or depend on a file that does. Making these portable is the
 * next step; remove each one from this list as it is fixed.
 */
val notYetPortable = listOf<String>(
)

/**
 * Android files replaced on the Mac by a hand-written twin in src/commonMain/kotlin/twins,
 * because most of their code needs Java or Android APIs. When upstream changes one of
 * these, mirror the change in its twin.
 */
val twinned = listOf(
    "io/github/aedev/flow/innertube/models/YouTubeLocale.kt",
    "io/github/aedev/flow/innertube/pages/CompactNumberSuffixes.kt",
    "io/github/aedev/flow/data/localmedia/LocalMediaIds.kt",
    "io/github/aedev/flow/data/profile/ProfileFiles.kt",
)

/** Java and Android imports, and the Mac stand-ins they're pointed at. */
val compatImports = mapOf(
    "androidx.paging.PagingData" to "io.github.aedev.flow.shared.compat.PagingData",
    "androidx.paging.filter" to "io.github.aedev.flow.shared.compat.filter",
    "androidx.paging.PagingSource" to "io.github.aedev.flow.shared.compat.PagingSource",
    "androidx.paging.PagingState" to "io.github.aedev.flow.shared.compat.PagingState",
    "androidx.lifecycle.SavedStateHandle" to "io.github.aedev.flow.shared.compat.SavedStateHandle",
    "com.google.gson.annotations.SerializedName" to "io.github.aedev.flow.shared.compat.SerializedName",
    "android.util.Log" to "io.github.aedev.flow.shared.compat.Log",
    "androidx.media3.common.text.Cue" to "io.github.aedev.flow.shared.compat.Cue",
    "androidx.media3.extractor.text.CuesWithTiming" to "io.github.aedev.flow.shared.compat.CuesWithTiming",
    "java.util.ArrayDeque" to "io.github.aedev.flow.shared.compat.ArrayDeque",
    "java.util.Base64" to "io.github.aedev.flow.shared.compat.Base64",
    "java.util.Locale" to "io.github.aedev.flow.shared.compat.Locale",
    "java.net.URLDecoder" to "io.github.aedev.flow.shared.compat.URLDecoder",
    "java.net.URI" to "io.github.aedev.flow.shared.compat.URI",
    "java.net.URLEncoder" to "io.github.aedev.flow.shared.compat.URLEncoder",
    "java.io.IOException" to "io.github.aedev.flow.shared.compat.IOException",
    "java.io.InterruptedIOException" to "io.github.aedev.flow.shared.compat.InterruptedIOException",
    "java.net.SocketTimeoutException" to "io.github.aedev.flow.shared.compat.SocketTimeoutException",
    "java.net.UnknownHostException" to "io.github.aedev.flow.shared.compat.UnknownHostException",
    "java.net.InetAddress" to "io.github.aedev.flow.shared.compat.InetAddress",
    "java.net.NetworkInterface" to "io.github.aedev.flow.shared.compat.NetworkInterface",
    "java.net.Inet4Address" to "io.github.aedev.flow.shared.compat.Inet4Address",
    "java.net.Inet6Address" to "io.github.aedev.flow.shared.compat.Inet6Address",
    "java.util.concurrent.ConcurrentHashMap" to "io.github.aedev.flow.shared.compat.ConcurrentHashMap",
    "java.util.concurrent.ConcurrentLinkedQueue" to "io.github.aedev.flow.shared.compat.ConcurrentLinkedQueue",
    "java.util.concurrent.atomic.AtomicInteger" to "io.github.aedev.flow.shared.compat.AtomicInteger",
    "java.util.concurrent.atomic.AtomicLong" to "io.github.aedev.flow.shared.compat.AtomicLong",
    "java.util.concurrent.atomic.AtomicBoolean" to "io.github.aedev.flow.shared.compat.AtomicBoolean",
    "androidx.annotation.VisibleForTesting" to "io.github.aedev.flow.shared.compat.VisibleForTesting",
    "androidx.collection.LruCache" to "io.github.aedev.flow.shared.compat.LruCache",
    "java.net.Proxy" to "io.github.aedev.flow.shared.compat.Proxy",
    "androidx.compose.runtime.Immutable" to "io.github.aedev.flow.shared.compat.Immutable",
    "androidx.compose.runtime.Stable" to "io.github.aedev.flow.shared.compat.Stable",
    "java.util.Calendar" to "io.github.aedev.flow.shared.compat.Calendar",
    "java.text.Normalizer" to "io.github.aedev.flow.shared.compat.Normalizer",
    "java.text.BreakIterator" to "io.github.aedev.flow.shared.compat.BreakIterator",
    "androidx.annotation.StringRes" to "io.github.aedev.flow.shared.compat.StringRes",
    // Generated from app/src/main/res/values/strings.xml, see portableAndroidSources.
    "io.github.aedev.flow.R" to "io.github.aedev.flow.shared.compat.R",
    "android.content.Context" to "io.github.aedev.flow.shared.compat.Context",
    "androidx.datastore.core.DataStore" to "io.github.aedev.flow.shared.compat.DataStore",
    "androidx.datastore.core.DataStoreFactory" to "io.github.aedev.flow.shared.compat.DataStoreFactory",
    "androidx.datastore.core.Serializer" to "io.github.aedev.flow.shared.compat.Serializer",
    "java.io.InputStream" to "io.github.aedev.flow.shared.compat.InputStream",
    "java.io.OutputStream" to "io.github.aedev.flow.shared.compat.OutputStream",
    "java.io.File" to "io.github.aedev.flow.shared.compat.File",
    "android.content.ComponentCallbacks2" to "io.github.aedev.flow.shared.compat.ComponentCallbacks2",
    "android.content.res.Configuration" to "io.github.aedev.flow.shared.compat.Configuration",
    "java.util.Random" to "io.github.aedev.flow.shared.compat.Random",
    "androidx.core.util.AtomicFile" to "io.github.aedev.flow.shared.compat.AtomicFile",
    "java.io.ByteArrayOutputStream" to "io.github.aedev.flow.shared.compat.ByteArrayOutputStream",
    "java.nio.charset.CodingErrorAction" to "io.github.aedev.flow.shared.compat.CodingErrorAction",
    "java.nio.charset.CharacterCodingException" to "kotlin.text.CharacterCodingException",
    "org.json.JSONObject" to "io.github.aedev.flow.shared.compat.JSONObject",
    "org.json.JSONArray" to "io.github.aedev.flow.shared.compat.JSONArray",
    "kotlinx.serialization.json.encodeToStream" to "io.github.aedev.flow.shared.compat.encodeToStream",
    "java.nio.ByteBuffer" to "io.github.aedev.flow.shared.compat.ByteBuffer",
    "java.nio.ByteOrder" to "io.github.aedev.flow.shared.compat.ByteOrder",
    "javax.inject.Singleton" to "io.github.aedev.flow.shared.compat.Singleton",
    "javax.inject.Inject" to "io.github.aedev.flow.shared.compat.Inject",
    "dagger.hilt.android.qualifiers.ApplicationContext" to "io.github.aedev.flow.shared.compat.ApplicationContext",
    "dagger.hilt.android.lifecycle.HiltViewModel" to "io.github.aedev.flow.shared.compat.HiltViewModel",
    "androidx.lifecycle.ViewModel" to "io.github.aedev.flow.shared.compat.ViewModel",
    "androidx.lifecycle.viewModelScope" to "io.github.aedev.flow.shared.compat.viewModelScope",
    "androidx.room.withTransaction" to "io.github.aedev.flow.shared.compat.withTransaction",
    "androidx.room.Entity" to "io.github.aedev.flow.shared.compat.Entity",
    "androidx.room.PrimaryKey" to "io.github.aedev.flow.shared.compat.PrimaryKey",
    "androidx.room.ColumnInfo" to "io.github.aedev.flow.shared.compat.ColumnInfo",
    "java.time.Instant" to "io.github.aedev.flow.shared.time.Instant",
    "java.time.ZoneId" to "io.github.aedev.flow.shared.time.ZoneId",
    "java.time.ZonedDateTime" to "io.github.aedev.flow.shared.compat.ZonedDateTime",
    "java.time.LocalDate" to "io.github.aedev.flow.shared.compat.LocalDate",
    "java.time.YearMonth" to "io.github.aedev.flow.shared.compat.YearMonth",
    "java.time.DayOfWeek" to "io.github.aedev.flow.shared.compat.DayOfWeek",
    "androidx.datastore.core.CorruptionException" to "io.github.aedev.flow.shared.compat.CorruptionException",
    "androidx.datastore.core.handlers.ReplaceFileCorruptionHandler" to
        "io.github.aedev.flow.shared.compat.ReplaceFileCorruptionHandler",
    "java.time.Duration" to "io.github.aedev.flow.shared.compat.Duration",
    "java.time.OffsetDateTime" to "io.github.aedev.flow.shared.compat.OffsetDateTime",
    "java.time.format.DateTimeParseException" to "io.github.aedev.flow.shared.compat.DateTimeParseException",
    "java.util.Date" to "io.github.aedev.flow.shared.compat.Date",
    "java.util.concurrent.ConcurrentLinkedQueue" to "io.github.aedev.flow.shared.compat.ConcurrentLinkedQueue",
    "java.io.StringReader" to "io.github.aedev.flow.shared.compat.StringReader",
    "org.xmlpull.v1.XmlPullParser" to "io.github.aedev.flow.shared.compat.XmlPullParser",
    "org.xmlpull.v1.XmlPullParserFactory" to "io.github.aedev.flow.shared.compat.XmlPullParserFactory",
)

/** Names the JVM gives every file without an import, and where the Mac finds them. */
val implicitImports = listOf(
    Regex("""\bSystem(\.|::)(currentTimeMillis|nanoTime)\b""") to "io.github.aedev.flow.shared.compat.System",
    Regex("""\bCharsets\.""") to "io.github.aedev.flow.shared.compat.Charsets",
    Regex("""\.toByteArray\((Charsets|\))""") to "io.github.aedev.flow.shared.compat.toByteArray",
    Regex("""\.toString\(Charsets""") to "io.github.aedev.flow.shared.compat.toString",
    Regex("""\bString\([^)]*Charsets""") to "io.github.aedev.flow.shared.compat.String",
    Regex("""(?<![.\w])synchronized\(""") to "io.github.aedev.flow.shared.compat.synchronized",
    Regex("""\.(lowercase|uppercase)\(Locale""") to "io.github.aedev.flow.shared.compat.lowercase",
    Regex("""\.(lowercase|uppercase)\(Locale""") to "io.github.aedev.flow.shared.compat.uppercase",
    Regex("""(?<![.\w])assert\(""") to "io.github.aedev.flow.shared.compat.assert",
    Regex(""""\.format\(""") to "io.github.aedev.flow.shared.compat.format",
    Regex("""@Volatile\b""") to "kotlin.concurrent.Volatile",
    Regex("""@JvmName\b""") to "kotlin.jvm.JvmName",
    Regex("""@JvmStatic\b""") to "kotlin.jvm.JvmStatic",
    Regex("""@JvmField\b""") to "kotlin.jvm.JvmField",
    Regex("""@JvmOverloads\b""") to "kotlin.jvm.JvmOverloads",
    Regex("""@JvmInline\b""") to "kotlin.jvm.JvmInline",
    Regex("""\bDispatchers\.IO\b""") to "kotlinx.coroutines.IO",
    Regex("""\bCharacter\.""") to "io.github.aedev.flow.shared.compat.Character",
    Regex("""\.codePointAt\(""") to "io.github.aedev.flow.shared.compat.codePointAt",
    Regex("""\.codePointBefore\(""") to "io.github.aedev.flow.shared.compat.codePointBefore",
    Regex("""\.codePointCount\(""") to "io.github.aedev.flow.shared.compat.codePointCount",
    Regex("""\.appendCodePoint\(""") to "io.github.aedev.flow.shared.compat.appendCodePoint",
    Regex("""\bConcurrentLinkedQueue\b""") to "io.github.aedev.flow.shared.compat.ConcurrentLinkedQueue",
    Regex("""\.getString\(R\.string\.""") to "io.github.aedev.flow.shared.compat.getString",
    Regex("""\.merge\(""") to "io.github.aedev.flow.shared.compat.merge",
    Regex("""\.putIfAbsent\(""") to "io.github.aedev.flow.shared.compat.putIfAbsent",
    Regex("""\.removeIf\b""") to "io.github.aedev.flow.shared.compat.removeIf",
    Regex("""\.toSortedMap\(""") to "io.github.aedev.flow.shared.compat.toSortedMap",
    Regex("""\bsortedSetOf\(""") to "io.github.aedev.flow.shared.compat.sortedSetOf",
    Regex("""\bThreadLocal\.""") to "io.github.aedev.flow.shared.compat.ThreadLocal",
    Regex("""::class\.java\b""") to "io.github.aedev.flow.shared.compat.java",
    Regex("""removeEldestEntry""") to "io.github.aedev.flow.shared.compat.LinkedHashMap",
    Regex("""\.replaceAll \{""") to "io.github.aedev.flow.shared.compat.replaceAll",
    Regex("""\.getOrDefault\(""") to "io.github.aedev.flow.shared.compat.getOrDefault",
    Regex("""\bInteger\.""") to "io.github.aedev.flow.shared.compat.Integer",
    Regex("""\.bufferedReader\(""") to "io.github.aedev.flow.shared.compat.bufferedReader",
)

val patchDir = projectDir.resolve("patches")
val portableOutput = layout.buildDirectory.dir("portable")

val portableAndroidSources by tasks.registering {
    val sourceRoot = androidSources
    val patchRoot = patchDir
    val includes = sharedFiles
    val skip = (notYetPortable + twinned).toSet()
    val imports = compatImports
    val implicit = implicitImports
    inputs.dir(sourceRoot)
    inputs.dir(patchRoot)
    inputs.file(rootDir.resolve("../../app/src/main/res/values/strings.xml"))
    inputs.property("files", includes + skip)
    outputs.dir(portableOutput)
    doLast {
        val out = portableOutput.get().asFile
        out.deleteRecursively()
        // "dir/**" matches everything under dir, "*" anything within one folder.
        val usedStrings = sortedSetOf<String>()
        val matchers = includes.map { pattern ->
            Regex(pattern.split("**").joinToString(".*") { part -> part.split("*").joinToString("[^/]*") { Regex.escape(it) } })
        }
        sourceRoot.walkTopDown().filter { it.isFile && it.extension == "kt" }.forEach { file ->
            val path = file.relativeTo(sourceRoot).invariantSeparatorsPath
            if (path in skip || matchers.none { it.matches(path) }) return@forEach
            var text = file.readText()

            val patch = patchRoot.resolve("$path.patch")
            if (patch.exists()) {
                val patchText = patch.readText()
                val finds = Regex("""<<<<<<< FIND\n(.*?)\n=======\n(.*?)\n?>>>>>>>""", RegexOption.DOT_MATCHES_ALL)
                for (block in finds.findAll(patchText)) {
                    val (find, replace) = block.destructured
                    check(find in text) { "patches/$path.patch no longer matches upstream: can't find\n$find" }
                    text = text.replace(find, replace)
                }
                // "<<<<<<< CUT FROM / ======= UP TO / >>>>>>>" drops code the Mac can't build yet.
                val cuts = Regex("""<<<<<<< CUT FROM\n(.*?)\n======= UP TO\n(.*?)\n>>>>>>>""", RegexOption.DOT_MATCHES_ALL)
                for (cut in cuts.findAll(patchText)) {
                    val (from, upTo) = cut.destructured
                    val start = text.indexOf(from)
                    val end = text.indexOf(upTo, startIndex = maxOf(start, 0))
                    check(start >= 0 && end > start) { "patches/$path.patch no longer matches upstream: can't cut from\n$from" }
                    text = text.removeRange(start, end)
                }
            }
            for ((from, to) in imports) {
                text = text.replace(Regex("""(?m)^import ${Regex.escape(from)}$"""), "import $to")
                // Fully qualified uses, e.g. java.net.URLDecoder.decode(...).
                text = text.replace(Regex("""(?<![\w.])${Regex.escape(from)}(?=\W)"""), to)
            }
            text = lockSynchronized(path, text)
            val added = implicit.filter { (pattern, name) ->
                pattern.containsMatchIn(text) && !Regex("""(?m)^import ${Regex.escape(name)}$""").containsMatchIn(text)
            }.map { it.second }.distinct()
            if (added.isNotEmpty()) {
                text = text.replaceFirst(Regex("""(?m)^(package [\w.]+)$"""), "$1\n\n" + added.joinToString("\n") { "import $it" })
            }

            out.resolve(path).apply { parentFile.mkdirs() }.writeText(text)
            usedStrings += Regex("""\bR\.string\.(\w+)""").findAll(text).map { it.groupValues[1] }
        }
        writeStringResources(out, usedStrings.sorted())
    }
}

/**
 * Kotlin/Native has no @Synchronized, and Android's code counts on it where its jobs share plain
 * lists and maps. Each such function takes the compat lock instead. Fails on a shape it can't read.
 */
fun lockSynchronized(path: String, source: String): String {
    var text = source
    val annotation = Regex("""(?m)^([ \t]*)@Synchronized[ \t]*\n""")
    while (true) {
        val found = annotation.find(text) ?: break
        val indent = found.groupValues[1].length
        fun unreadable(): Nothing = error("$path: can't add a lock to the @Synchronized function at\n" + text.substring(found.range.first).take(200))
        val start = text.indexOf("fun ", found.range.last).takeIf { it >= 0 } ?: unreadable()
        // Past the parameters, to the body: "{" for a block, "=" for an expression.
        var i = text.indexOf('(', start)
        var depth = 0
        do {
            if (text[i] == '(') depth++ else if (text[i] == ')') depth--
            i++
        } while (depth > 0)
        val signatureEnd = i
        while (text[i] != '{' && text[i] != '=') i++
        text =
            if (text[i] == '{') {
                // Android's blocks hold no braces in strings or comments that would upset the count.
                var end = i
                var braces = 0
                do {
                    if (text[end] == '{') braces++ else if (text[end] == '}') braces--
                    end++
                } while (braces > 0)
                text.substring(0, i + 1) + " globalLock(); try {" + text.substring(i + 1, end - 1) +
                    "} finally { globalUnlock() } " + text.substring(end - 1)
            } else {
                // Without a written type, wrapping could change what the function returns.
                if (':' !in text.substring(signatureEnd, i)) unreadable()
                // The expression ends before a blank line or a line indented no further than the function.
                var end = text.indexOf('\n', i).let { if (it < 0) text.length else it }
                while (end < text.length) {
                    val next = text.substring(end + 1).substringBefore('\n')
                    if (next.isBlank() || next.takeWhile { it == ' ' }.length <= indent) break
                    end += 1 + next.length
                }
                text.substring(0, i + 1) + " synchronized(this) {" + text.substring(i + 1, end) + " }" + text.substring(end)
            }
        text = text.removeRange(found.range)
    }
    check(!Regex("""@(get:|set:)?Synchronized\b""").containsMatchIn(text)) { "$path: an @Synchronized that isn't on its own line above a function" }
    text = text.replace(Regex("""(?m)^import (kotlin\.jvm\.|io\.github\.aedev\.flow\.shared\.compat\.)Synchronized\n"""), "")
    if (text != source) {
        val names = listOf("globalLock", "globalUnlock", "synchronized")
            .filter { Regex("""(?<![.\w])$it\(""").containsMatchIn(text) }
            .map { "import io.github.aedev.flow.shared.compat.$it" }
            .filter { it !in text }
        if (names.isNotEmpty()) text = text.replaceFirst(Regex("""(?m)^(package [\w.]+)$"""), "$1\n\n" + names.joinToString("\n"))
    }
    return text
}

/**
 * The shared files name Android string resources (R.string.x). The Mac gets an R with the
 * same names, whose ids index the app's English strings.xml; R.text(id) reads one.
 */
fun writeStringResources(out: File, names: List<String>) {
    val xml = rootDir.resolve("../../app/src/main/res/values/strings.xml").readText()
    val texts = names.map { name ->
        val raw = Regex("""<string name="${Regex.escape(name)}"[^>]*>(.*?)</string>""", RegexOption.DOT_MATCHES_ALL)
            .find(xml)?.groupValues?.get(1) ?: error("strings.xml has no string named $name")
        raw.replace("\\'", "'").replace("\\\"", "\"").replace("&amp;", "&").replace("&lt;", "<").replace("&gt;", ">")
    }
    fun literal(text: String) = "\"" + text.replace("\\", "\\\\").replace("\"", "\\\"").replace("$", "\\$").replace("\n", "\\n") + "\""
    val code = buildString {
        appendLine("// Generated by portableAndroidSources from app/src/main/res/values/strings.xml.")
        appendLine("package io.github.aedev.flow.shared.compat")
        appendLine()
        appendLine("object R {")
        appendLine("    object string {")
        names.forEachIndexed { index, name -> appendLine("        const val $name = $index") }
        appendLine("    }")
        appendLine()
        appendLine("    private val texts = arrayOf<String>(")
        texts.forEach { appendLine("        ${literal(it)},") }
        appendLine("    )")
        appendLine()
        appendLine("    /** The English text of a string id. */")
        appendLine("    fun text(id: Int): String = texts[id]")
        appendLine("}")
    }
    out.resolve("io/github/aedev/flow/shared/compat/R.kt").apply { parentFile.mkdirs() }.writeText(code)
}

kotlin {
    jvm()
    val xcf = XCFramework("FlowShared")
    listOf(macosArm64(), macosX64()).forEach { target ->
        target.binaries.framework {
            baseName = "FlowShared"
            isStatic = true
            xcf.add(this)
        }
    }

    sourceSets {
        commonMain {
            kotlin.srcDir(portableAndroidSources)
            dependencies {
                implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.11.0")
                implementation("org.jetbrains.kotlinx:kotlinx-coroutines-core:1.11.0")
                implementation("io.ktor:ktor-client-core:3.5.2")
                implementation("io.ktor:ktor-client-content-negotiation:3.5.2")
                implementation("io.ktor:ktor-serialization-kotlinx-json:3.5.2")
                implementation("io.ktor:ktor-client-encoding:3.5.2")
                // The server a TV fetches a cast from (twins/player/dlna/CastProxy).
                implementation("io.ktor:ktor-network:3.5.2")
            }
        }
        commonTest.dependencies {
            implementation("org.jetbrains.kotlinx:kotlinx-coroutines-test:1.11.0")
            implementation(kotlin("test"))
        }
        // FlowNeuro's word lists. The Mac app bundles the same folder (see project.yml).
        jvmMain.get().resources.srcDir(rootDir.resolve("../../app/src/main/resources"))
        jvmMain.dependencies {
            implementation("io.ktor:ktor-client-okhttp:3.5.2")
        }
        appleMain.dependencies {
            implementation("io.ktor:ktor-client-darwin:3.5.2")
        }
    }
}
