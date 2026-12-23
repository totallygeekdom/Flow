package io.github.aedev.flow.shared

import io.github.aedev.flow.data.local.ChannelSubscription
import io.github.aedev.flow.data.local.LikedVideoInfo
import io.github.aedev.flow.data.local.VideoHistoryEntry
import io.github.aedev.flow.data.local.WatchedThreshold
import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.shared.compat.Context
import kotlinx.coroutines.flow.MutableStateFlow

/** The settings Android's Home reads, with Android's starting values. */
data class MacHomeSettings(
    val region: String = "US",
    val subscriptionsOnHome: Boolean = true,
    val shortsShelf: Boolean = true,
    val hideWatched: Boolean = false,
    val watchedThreshold: WatchedThreshold = WatchedThreshold.PERCENT_90,
    val continueWatching: Boolean = true,
    val hideWatchedShorts: Boolean = true,
)

/**
 * What the Swift app holds that Android's Home reads from its databases. The Swift side owns
 * the data; it passes a fresh copy whenever something changes, and the twins read from here.
 */
internal object MacHomeData {
    var context: Context? = null
    val settings = MutableStateFlow(MacHomeSettings())
    val subscriptions = MutableStateFlow<List<ChannelSubscription>>(emptyList())

    /** The uploads the Subscriptions page has loaded (RSS), which carry no lengths. */
    val rssFeed = MutableStateFlow<List<Video>>(emptyList())
    val history = MutableStateFlow<List<VideoHistoryEntry>>(emptyList())
    val liked = MutableStateFlow<List<LikedVideoInfo>>(emptyList())
    val disliked = MutableStateFlow<Set<String>>(emptySet())
    val playlistVideos = MutableStateFlow<List<Video>>(emptyList())

    fun requireContext(): Context = context ?: error("FlowHome.start wasn't called")
}
