package io.github.aedev.flow.shared

import java.util.concurrent.ConcurrentHashMap

internal actual object KeyValueStore {
    private val values = ConcurrentHashMap<String, Any>()

    actual fun has(key: String): Boolean = values.containsKey(key)

    actual fun boolean(key: String): Boolean = values[key] as? Boolean ?: false

    actual fun long(key: String): Long = (values[key] as? Number)?.toLong() ?: 0L

    actual fun string(key: String): String = values[key] as? String ?: ""

    @Suppress("UNCHECKED_CAST")
    actual fun stringSet(key: String): Set<String> = values[key] as? Set<String> ?: emptySet()

    actual fun set(key: String, value: Any?) {
        if (value == null) values.remove(key) else values[key] = value
    }
}
