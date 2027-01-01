package io.github.aedev.flow.ui.components.shared.card

/** The settings of Android's card preferences that decide what DeArrow may replace. */
data class VideoCardPreferences(
    val deArrowEnabled: Boolean = false,
    val deArrowThumbnailsOnly: Boolean = false,
    val deArrowTitlesOnly: Boolean = false,
)
