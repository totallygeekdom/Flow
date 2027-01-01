package io.github.aedev.flow.ui.components

import io.github.aedev.flow.data.model.DeArrowResult

// The part of ui/components/DeArrowState.kt that isn't Compose.
internal data class DeArrowLookup(
    val result: DeArrowResult?,
    val answered: Boolean,
)
