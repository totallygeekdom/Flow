package compat

import io.github.aedev.flow.shared.compat.DataStoreFactory
import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.compat.InputStream
import io.github.aedev.flow.shared.compat.OutputStream
import io.github.aedev.flow.shared.compat.Serializer
import io.github.aedev.flow.shared.compat.bufferedReader
import io.github.aedev.flow.shared.compat.toByteArray
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking

class DataStoreTests {
    private object Counter : Serializer<Int> {
        override val defaultValue = 0

        override suspend fun readFrom(input: InputStream): Int = input.bufferedReader().readText().trim().toIntOrNull() ?: defaultValue

        override suspend fun writeTo(t: Int, output: OutputStream) = output.write(t.toString().toByteArray())
    }

    @Test
    fun updatesPersistAcrossStores() = runBlocking {
        val dir = Files.createTempDirectory("store").toString()
        val file = File("$dir/datastore/counter.json")
        val store = DataStoreFactory.create(Counter) { file }
        assertEquals(0, store.data.first())
        store.updateData { it + 2 }
        store.updateData { it + 3 }
        assertEquals(5, store.data.first())
        assertEquals(5, DataStoreFactory.create(Counter) { file }.data.first())
    }
}
