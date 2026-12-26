package io.github.aedev.flow.shared

import androidx.room.Room
import androidx.room.RoomDatabase
import io.github.aedev.flow.sync2.data.LinkedDatabase

internal actual fun linkedDatabaseBuilder(path: String): RoomDatabase.Builder<LinkedDatabase> =
    Room.databaseBuilder<LinkedDatabase>(name = path)
