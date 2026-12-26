package io.github.aedev.flow.sync2

import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.openLinkedDatabase
import io.github.aedev.flow.sync2.data.GroupRecord
import io.github.aedev.flow.sync2.data.RosterRow
import io.github.aedev.flow.sync2.data.SentRecord
import kotlin.random.Random
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.test.runTest

/** Android's database, opened as the Mac opens it: what was written is still there after closing. */
class LinkedStoreTest {
    @Test
    fun keepsTheGroupAndTheSentLedgerAcrossReopening() =
        runTest {
            val directory = File("build/test-databases/${Random.nextLong()}").apply { mkdirs() }
            val path = File(directory, "linked.db").path
            val group = GroupRecord("group", "lan", null, "link", ownSeq = 3)

            val first = openLinkedDatabase(path)
            first.groups().saveGroup(group)
            first.groups().replaceRoster(listOf(RosterRow(2, "two"), RosterRow(1, "one")))
            first.sent().upsert(listOf(SentRecord("link", "likes", "a", "old", 1)))
            first.sent().upsert(listOf(SentRecord("link", "likes", "a", "new", 2), SentRecord("link", "likes", "b", "hash", 3)))
            first.close()

            val second = openLinkedDatabase(path)
            assertEquals(group, second.groups().group())
            assertEquals(listOf("one", "two"), second.groups().roster().map { it.entry })
            assertEquals(listOf("new", "hash"), second.sent().forCollection("link", "likes").sortedBy { it.recordKey }.map { it.hash })
            assertEquals(3L, second.sent().lastSent("link").single().sentAt)
            second.close()
            directory.deleteRecursively()
        }
}
