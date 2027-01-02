package io.github.aedev.flow.shared

import java.util.concurrent.ConcurrentHashMap

internal actual object KeyValueStore {
    private val suites = ConcurrentHashMap<String, ConcurrentHashMap<String, Any>>()

    private fun values(key: String) = suites.getOrPut(SettingsScope.suite(key).orEmpty()) { ConcurrentHashMap() }

    actual fun has(key: String): Boolean = values(key).containsKey(key)

    actual fun boolean(key: String): Boolean = values(key)[key] as? Boolean ?: false

    actual fun long(key: String): Long = (values(key)[key] as? Number)?.toLong() ?: 0L

    actual fun string(key: String): String = values(key)[key] as? String ?: ""

    @Suppress("UNCHECKED_CAST")
    actual fun stringSet(key: String): Set<String> = values(key)[key] as? Set<String> ?: emptySet()

    actual fun removeSuite(name: String) {
        suites.remove(name)
    }

    actual fun set(key: String, value: Any?) {
        if (value == null) values(key).remove(key) else values(key)[key] = value
    }
}
