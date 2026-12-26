package io.github.aedev.flow.data.local

import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.compat.Log
import kotlinx.serialization.KSerializer
import kotlinx.serialization.json.Json

/** One value kept as a JSON file, standing in for an Android table. */
internal class JsonFile<T>(
    private val file: File,
    private val serializer: KSerializer<T>,
) {
    fun read(): T? =
        try {
            if (file.exists()) json.decodeFromString(serializer, file.readText()) else null
        } catch (e: Exception) {
            Log.e("JsonFile", "Couldn't read ${file.name}", e)
            null
        }

    fun write(value: T) {
        try {
            file.writeText(json.encodeToString(serializer, value))
        } catch (e: Exception) {
            Log.e("JsonFile", "Couldn't save ${file.name}", e)
        }
    }

    private companion object {
        val json = Json { ignoreUnknownKeys = true }
    }
}
