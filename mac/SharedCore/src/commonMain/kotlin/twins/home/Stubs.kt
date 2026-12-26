package io.github.aedev.flow.ui.screens.home

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.data.recommendation.RankTrace

/** Android's Diagnostics can record Home's decisions; the Mac has no Diagnostics page. */
internal class HomeSnapshotRecorder {
    suspend fun isRecording(): Boolean = false

    @Suppress("UNUSED_PARAMETER")
    suspend fun record(
        createdAt: Long,
        subscriptions: Set<String>,
        watched: Set<String>,
        discovery: List<Pair<String, List<Video>>>,
        related: RelatedGraphFetchResult,
        subscriptionFeed: List<Video>,
        memory: List<Video>,
        page: List<Video>,
        sourceOf: (String) -> FeedSource?,
        trace: RankTrace,
    ) = Unit

    @Suppress("UNUSED_PARAMETER")
    suspend fun recordShown(videos: List<Video>, origins: Map<String, HomeCardOrigin>, trace: RankTrace) = Unit
}
