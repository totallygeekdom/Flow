package io.github.aedev.flow.sync2.service

import io.github.aedev.flow.sync.crypto.SyncBytes
import io.github.aedev.flow.sync2.crypto.MemberSecrets
import io.github.aedev.flow.sync2.data.GroupRecord
import io.github.aedev.flow.sync2.data.LinkedDatabase
import io.github.aedev.flow.sync2.data.toEntries
import io.github.aedev.flow.sync2.engine.Session
import io.github.aedev.flow.sync2.linking.deviceNames
import io.github.aedev.flow.sync2.roster.Role
import io.github.aedev.flow.sync2.roster.replayRoster
import io.github.aedev.flow.sync2.store.GroupStore
import io.github.aedev.flow.sync2.store.LocalStore
import kotlinx.coroutines.flow.Flow

/** A device of the group, this one included. */
data class LinkedDevice(
    val id: String,
    val name: String,
    val platform: String,
    val thisDevice: Boolean,
    val seen: Long? = null,
)

/** The part of Android's LinkedActions that "Play on" reads. */
class LinkedActions(
    private val db: LinkedDatabase,
    private val local: LocalStore,
    private val keys: suspend () -> MemberSecrets,
) {
    val group: Flow<GroupRecord?> = db.groups().observeGroup()

    suspend fun devices(): List<LinkedDevice> {
        val device = keys()
        val me = SyncBytes.toHex(device.did)
        val state = replayRoster(db.groups().roster().toEntries())
        // Names need the group's keys; without them the devices are still listed.
        val names = runCatching { deviceNames(Session.openForLan(db, GroupStore(local, null), device)) }.getOrDefault(emptyMap())
        return state.members
            .filter { (_, member) -> member.role == Role.DEVICE }
            .keys
            .map { LinkedDevice(it, names[it]?.name.orEmpty(), names[it]?.platform.orEmpty(), it == me) }
    }
}
