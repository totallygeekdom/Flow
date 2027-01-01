package io.github.aedev.flow.shared

import io.github.aedev.flow.sync.crypto.SyncBytes
import io.github.aedev.flow.sync2.crypto.MemberSecrets
import io.github.aedev.flow.sync2.data.GroupRecord
import io.github.aedev.flow.sync2.data.LinkedDatabase
import io.github.aedev.flow.sync2.data.serverUrl
import io.github.aedev.flow.sync2.data.webDavUrl
import io.github.aedev.flow.sync2.device.SecretSlot
import io.github.aedev.flow.sync2.device.WebDavLogin
import io.github.aedev.flow.sync2.store.FileLayout
import io.github.aedev.flow.sync2.store.GroupStore
import io.github.aedev.flow.sync2.store.LocalStore
import io.github.aedev.flow.sync2.store.ServerStore
import io.github.aedev.flow.sync2.store.StoreException
import io.github.aedev.flow.sync2.store.StoreLogin
import io.github.aedev.flow.sync2.store.WebDavStore
import io.github.aedev.flow.sync2.store.checkFolder
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/**
 * A WebDAV group's folder and its login: the Mac's part of Android's StoreCredentials and LinkedSync.
 * [slot] keeps the login, the Keychain in the app.
 */
internal class SharedFolder(
    private val slot: SecretSlot,
) {
    @Serializable
    private data class Saved(
        val login: WebDavLogin? = null,
        val pending: WebDavLogin? = null,
    )

    private suspend fun read(): Saved =
        slot.read()?.let { runCatching { Json.decodeFromString(Saved.serializer(), it) }.getOrNull() } ?: Saved()

    private suspend fun write(saved: Saved) = slot.write(Json.encodeToString(Saved.serializer(), saved))

    suspend fun login(): WebDavLogin? = read().login

    suspend fun save(login: WebDavLogin) = write(read().copy(login = login))

    /** The login that replaces the saved one once the folder refuses it (spec/protocol.md, Replacing a store's login). */
    suspend fun savePending(login: StoreLogin) = write(read().copy(pending = WebDavLogin(login.user, login.password)))

    suspend fun clear() {
        if (slot.read() != null) write(Saved())
    }

    /** The folder's address with its saved login, as a store of [device]'s objects. */
    suspend fun remote(
        url: String,
        device: MemberSecrets,
    ): FileLayout {
        val login = login()?.takeIf { !it.refused } ?: throw StoreException.LoginRefused()
        val folder = WebDavStore.connect(url, login.user, login.password, login.conditional)
        return FileLayout(folder, SyncBytes.toHex(device.did))
    }

    /** Whether the folder takes [login] and still holds the group; if so it replaces the saved one. */
    suspend fun adopt(
        db: LinkedDatabase,
        login: StoreLogin,
    ): Boolean {
        val record = db.groups().group() ?: return false
        val url = record.webDavUrl ?: return false
        val conditional = checkFolder(WebDavStore.connect(url, login.user, login.password), record.groupId) ?: return false
        write(Saved(WebDavLogin(login.user, login.password, conditional)))
        db.groups().forgetLoginChange()
        return true
    }

    /** The folder refused the login: tries the pending one once, and otherwise nothing more is sent until it is entered again. */
    suspend fun refused(db: LinkedDatabase) {
        val saved = read()
        val login = saved.login?.takeUnless { it.refused } ?: return
        val adopted =
            saved.pending?.let { pending ->
                try {
                    adopt(db, StoreLogin(pending.user, pending.password))
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    false
                }
            } ?: false
        if (!adopted) save(login.copy(refused = true))
    }
}

/** What this device holds of [record]'s group, with its Flow server or WebDAV folder when it lives on one. */
internal suspend fun groupStore(
    record: GroupRecord,
    device: MemberSecrets,
    local: LocalStore,
    folder: SharedFolder?,
): GroupStore {
    val server = record.serverUrl?.let { ServerStore.connect(it, device, record.instance, record.groupId) }
    return GroupStore(local, server ?: record.webDavUrl?.let { checkNotNull(folder).remote(it, device) })
}
