package io.github.aedev.flow.shared

/**
 * Where the shared code keeps its settings: the Mac's UserDefaults, so SwiftUI's @AppStorage and
 * Kotlin read the same values. A JVM test keeps them in memory.
 */
internal expect object KeyValueStore {
    fun has(key: String): Boolean

    fun boolean(key: String): Boolean

    fun long(key: String): Long

    fun string(key: String): String

    fun stringSet(key: String): Set<String>

    /** A Boolean, Int, Long, String or Set<String>; null removes the setting. */
    fun set(key: String, value: Any?)
}
