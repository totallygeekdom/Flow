package io.github.aedev.flow.shared

import io.github.aedev.flow.shared.compat.synchronized
import platform.Foundation.NSUserDefaults

internal actual object KeyValueStore {
    private val suites = mutableMapOf<String, NSUserDefaults>()

    private fun defaults(key: String): NSUserDefaults {
        val name = SettingsScope.suite(key) ?: return NSUserDefaults.standardUserDefaults
        return synchronized(suites) { suites.getOrPut(name) { NSUserDefaults(suiteName = name) } }
    }

    actual fun has(key: String): Boolean = defaults(key).objectForKey(key) != null

    actual fun boolean(key: String): Boolean = defaults(key).boolForKey(key)

    actual fun long(key: String): Long = defaults(key).integerForKey(key)

    actual fun string(key: String): String = defaults(key).stringForKey(key).orEmpty()

    actual fun stringSet(key: String): Set<String> =
        defaults(key).stringArrayForKey(key)?.filterIsInstance<String>()?.toSet().orEmpty()

    actual fun removeSuite(name: String) {
        synchronized(suites) { suites.remove(name) }
        NSUserDefaults.standardUserDefaults.removePersistentDomainForName(name)
    }

    actual fun set(key: String, value: Any?) {
        val defaults = defaults(key)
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
