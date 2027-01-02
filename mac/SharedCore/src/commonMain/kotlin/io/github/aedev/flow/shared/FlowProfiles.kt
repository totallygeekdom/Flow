package io.github.aedev.flow.shared

import io.github.aedev.flow.data.profile.Profile
import io.github.aedev.flow.data.profile.ProfileAvatar
import io.github.aedev.flow.data.profile.ProfileRegistry
import io.github.aedev.flow.data.profile.ProfileRegistryState
import io.github.aedev.flow.data.profile.RunningProfile
import io.github.aedev.flow.shared.compat.File
import kotlinx.coroutines.flow.first

/** One profile. A blank [name] is shown as "Default", which only the default profile can have. */
data class SharedProfile(
    val id: String,
    val name: String,
    val colorKey: String,
    /** "initial", "emoji" or "photo". */
    val avatarKind: String,
    val emoji: String,
    val photoVersion: Long,
)

data class SharedProfiles(
    val profiles: List<SharedProfile>,
    val defaultId: String,
    val activeId: String,
)

/** The profile this launch runs as. [id] is blank when no list of profiles could be read. */
data class SharedRunningProfile(val id: String, val isDefault: Boolean, val afterSwitch: Boolean)

/**
 * Android's profile list, kept in [directory] as `datastore/profiles_registry.json`, the one store every profile
 * shares. Make one per process: two would overwrite each other's writes.
 */
class FlowProfiles(directory: String) {
    private val file = File(File(directory), "datastore/${ProfileRegistry.FILE_NAME}")
    private val registry = ProfileRegistry(file)

    val maxProfiles: Int get() = ProfileRegistry.MAX_PROFILES

    /**
     * Read at launch, before any store opens. With no readable list this is the default profile, whose files are
     * where they were before there were profiles, and nothing is written.
     */
    fun running(): SharedRunningProfile =
        ProfileRegistry.peek(file)?.shared() ?: SharedRunningProfile(id = "", isDefault = true, afterSwitch = false)

    /** The list, adding the default profile the first time. */
    suspend fun load(): SharedProfiles {
        registry.running()
        return registry.state.first().shared()
    }

    /** Null when there are already [maxProfiles]. */
    suspend fun add(name: String, colorKey: String, avatarKind: String, emoji: String): SharedProfile? =
        registry.add(name.trim(), colorKey, ProfileAvatar(kind = avatarKind, emoji = emoji))?.shared()

    /**
     * Adds the profiles a master backup brings that this Mac doesn't have, under their own ids. False, with nothing
     * added, when they wouldn't all fit.
     */
    suspend fun addRestored(profiles: List<SharedProfile>): Boolean =
        registry.addRestored(
            profiles.map {
                Profile(it.id, it.name, it.colorKey, ProfileAvatar(it.avatarKind, it.emoji, it.photoVersion))
            },
        )

    suspend fun rename(id: String, name: String): Boolean = registry.rename(id, name.trim())

    suspend fun setAppearance(id: String, colorKey: String, avatarKind: String, emoji: String, photoVersion: Long): Boolean =
        registry.setAppearance(id, colorKey, ProfileAvatar(kind = avatarKind, emoji = emoji, photoVersion = photoVersion))

    /** Takes a profile off the list; the app then deletes its files. Never the default or the running one. */
    suspend fun remove(id: String): Boolean = registry.remove(id)

    /** Makes [id] the profile the next launch runs as. */
    suspend fun setActive(id: String): Boolean = registry.setActive(id)

    /** True once, in the first launch after a switch. */
    suspend fun finishPostSwitch(): Boolean = registry.finishPostSwitch()

    /**
     * For a profile other than the default: the shared code reads and writes its settings in
     * [suiteName], except [deviceKeys], which every profile shares. Call before anything reads one.
     */
    fun useSettings(suiteName: String, deviceKeys: Set<String>) = SettingsScope.use(suiteName, deviceKeys)

    private fun RunningProfile.shared() = SharedRunningProfile(id, isDefault, afterSwitch)

    private fun Profile.shared() = SharedProfile(id, name, colorKey, avatar.kind, avatar.emoji, avatar.photoVersion)

    private fun ProfileRegistryState.shared() =
        SharedProfiles(profiles.map { it.shared() }, defaultId.orEmpty(), activeId.orEmpty())
}
