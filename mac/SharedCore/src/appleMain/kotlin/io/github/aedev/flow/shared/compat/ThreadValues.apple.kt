package io.github.aedev.flow.shared.compat

import kotlin.native.concurrent.ThreadLocal as PerThread

@PerThread
private val values = HashMap<Any, Any?>()

internal actual fun threadValues(): MutableMap<Any, Any?> = values
