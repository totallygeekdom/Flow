package io.github.aedev.flow.shared

import platform.Foundation.NSUserDefaults

internal actual object KeyValueStore {
    private val defaults get() = NSUserDefaults.standardUserDefaults

    actual fun has(key: String): Boolean = defaults.objectForKey(key) != null

    actual fun boolean(key: String): Boolean = defaults.boolForKey(key)

    actual fun long(key: String): Long = defaults.integerForKey(key)

    actual fun string(key: String): String = defaults.stringForKey(key).orEmpty()

    actual fun stringSet(key: String): Set<String> =
        defaults.stringArrayForKey(key)?.filterIsInstance<String>()?.toSet().orEmpty()

    actual fun set(key: String, value: Any?) {
        when (value) {
            null -> defaults.removeObjectForKey(key)
            is Boolean -> defaults.setBool(value, key)
            is Int -> defaults.setInteger(value.toLong(), key)
            is Long -> defaults.setInteger(value, key)
            is Set<*> -> defaults.setObject(value.toList(), key)
            else -> defaults.setObject(value.toString(), key)
        }
    }
}
