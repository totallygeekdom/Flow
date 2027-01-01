package io.github.aedev.flow.data.profile

import io.github.aedev.flow.shared.compat.Context
import io.github.aedev.flow.shared.compat.File

/**
 * Twin of the Android ProfileFiles: where each store's file lives. On the Mac the app hands each engine the
 * running profile's folder (FlowProfiles), and a switch relaunches it, so every scope shares that folder.
 */
object ProfileFiles {
    fun dataStore(context: Context, scope: StoreScope, fileName: String): File = file(context, scope, "datastore/$fileName")

    @Suppress("UNUSED_PARAMETER")
    fun file(context: Context, scope: StoreScope, name: String): File = context.filesDir.resolve(name)

    fun noBackupRoot(context: Context): File = context.filesDir.resolve("no_backup")
}

private val SafeProfileId = Regex("[A-Za-z0-9-]{1,64}")

/** Profile ids become folder names, so anything that could step outside its folder is refused. */
internal fun isSafeProfileId(id: String?): Boolean = id != null && SafeProfileId.matches(id)
