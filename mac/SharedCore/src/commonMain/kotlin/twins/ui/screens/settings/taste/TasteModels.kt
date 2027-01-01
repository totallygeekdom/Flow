package io.github.aedev.flow.ui.screens.settings.taste

// The two rows Android declares in TasteViewModel.kt, which the Mac can't build. TasteTopics.kt
// fills them, and is Android's own file.

internal data class TasteGroup(
    val id: String,
    val label: String,
    /** This group's weight relative to the strongest group, 0..1. */
    val share: Float,
    val evidence: Int,
    val members: List<TasteTopic>,
    val pick: String? = null,
    val keys: List<String> = emptyList(),
)

internal data class TasteTopic(
    val id: String,
    val label: String,
    /** This topic's weight relative to the strongest learned one, 0..1; none for a pick. */
    val share: Float?,
    val preferred: Boolean,
    /** Watches, likes and searches behind it ([evidenceOf]). */
    val evidence: Int = 0,
    val blocked: Boolean = false,
    val standsFor: List<String> = emptyList(),
)
