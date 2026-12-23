package io.github.aedev.flow.sync.apply

import io.github.aedev.flow.sync.protocol.SyncSerialization

/** Twin of the class in Android's SyncApplier.kt, whose applier is written against the app's own stores. */
class ReceivedCollection(
    val lines: List<String>,
    knownHash: String? = null,
) {
    val hash: String by lazy { knownHash ?: SyncSerialization.collectionHash(lines) }
}
