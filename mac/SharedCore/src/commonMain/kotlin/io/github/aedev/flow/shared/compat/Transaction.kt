package io.github.aedev.flow.shared.compat

import io.github.aedev.flow.data.local.AppDatabase

/** androidx.room.withTransaction: the feed's rows are the only table written this way. */
suspend fun <R> AppDatabase.withTransaction(block: suspend () -> R): R = cacheDao().transaction(block)
