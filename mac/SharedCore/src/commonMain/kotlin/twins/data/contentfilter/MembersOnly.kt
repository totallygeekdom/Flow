package io.github.aedev.flow.data.contentfilter

import io.github.aedev.flow.data.model.Video
import io.github.aedev.flow.innertube.pages.renderer.FeedItem
import io.github.aedev.flow.innertube.pages.renderer.videoOrNull

// Twin of the parts of data/contentfilter/MembersOnlyFilter.kt that FlowNeuro and channel pages use; the rest
// is a Hilt-injected flow over PlayerPreferences.
val Video.isMembersOnly: Boolean get() = membersOnlyText != null

fun FeedItem.isMembersOnly(): Boolean = videoOrNull()?.isMembersOnly == true
