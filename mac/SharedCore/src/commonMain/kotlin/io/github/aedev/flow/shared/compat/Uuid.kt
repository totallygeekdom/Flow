package io.github.aedev.flow.shared.compat

import kotlin.uuid.ExperimentalUuidApi
import kotlin.uuid.Uuid

/** `java.util.UUID`, for the random ids Android's stores hand out. */
object UUID {
    /** Reads as `java.util.UUID.randomUUID().toString()`: lower case with dashes. */
    @OptIn(ExperimentalUuidApi::class)
    fun randomUUID(): Any = Uuid.random()
}
