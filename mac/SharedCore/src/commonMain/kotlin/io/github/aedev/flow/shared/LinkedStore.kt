package io.github.aedev.flow.shared

import androidx.room.RoomDatabase
import androidx.sqlite.driver.bundled.BundledSQLiteDriver
import io.github.aedev.flow.sync2.data.LinkedDatabase
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.IO

/** Android's linked-devices database (groups, roster, what was sent and held), in the file at [path]. */
fun openLinkedDatabase(path: String): LinkedDatabase =
    linkedDatabaseBuilder(path)
        .setDriver(BundledSQLiteDriver())
        .setQueryCoroutineContext(Dispatchers.IO)
        .build()

/** Room's builder is declared per platform. */
internal expect fun linkedDatabaseBuilder(path: String): RoomDatabase.Builder<LinkedDatabase>
