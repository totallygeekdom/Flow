package io.github.aedev.flow.data.profile

import io.github.aedev.flow.shared.compat.Context
import io.github.aedev.flow.shared.compat.File

/**
 * Twin of the Android ProfileFiles: where each store's file lives. The Mac has one
 * profile for now, so every scope shares the app's files folder.
 */
object ProfileFiles {
    fun dataStore(context: Context, scope: StoreScope, fileName: String): File = file(context, scope, "datastore/$fileName")

    @Suppress("UNUSED_PARAMETER")
    fun file(context: Context, scope: StoreScope, name: String): File = context.filesDir.resolve(name)

    fun noBackupRoot(context: Context): File = context.filesDir.resolve("no_backup")
}
