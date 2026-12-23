package io.github.aedev.flow.shared.compat

private val values = java.lang.ThreadLocal.withInitial { HashMap<Any, Any?>() }

internal actual fun threadValues(): MutableMap<Any, Any?> = values.get()
