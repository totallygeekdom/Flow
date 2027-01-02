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

    /** Deletes everything kept in a profile's suite. */
    fun removeSuite(name: String)
}

/**
 * Which settings file a key is in. A profile other than the default has its own, and everything
 * shared between profiles stays with the default's. Set once by [FlowProfiles.useSettings], before
 * anything reads a setting.
 */
internal object SettingsScope {
    private var profileSuite: String? = null
    private var shared: Set<String> = emptySet()

    fun use(suiteName: String?, deviceKeys: Set<String>) {
        profileSuite = suiteName
        shared = deviceKeys
    }

    /** The profile's suite for [key], or null for the app's own settings. */
    fun suite(key: String): String? = profileSuite?.takeUnless { key in shared }
}
