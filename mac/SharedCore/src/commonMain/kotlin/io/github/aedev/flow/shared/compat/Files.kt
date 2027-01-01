package io.github.aedev.flow.shared.compat

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** `java.io.File`, for the few things FlowNeuro's stores do with one. */
class File(val path: String) {
    constructor(parent: File?, child: String) : this(parent?.path?.trimEnd('/')?.plus("/").orEmpty() + child)

    val name: String get() = path.substringAfterLast('/')
    val parentFile: File? get() = path.substringBeforeLast('/', "").takeIf { it.isNotEmpty() }?.let(::File)

    fun exists(): Boolean = platformFileExists(path)

    fun mkdirs(): Boolean = platformMakeDirectories(path)

    fun delete(): Boolean = platformDeleteFile(path)

    fun readText(): String = platformReadFile(path) ?: throw IOException("can't read $path")

    fun writeText(text: String) {
        parentFile?.mkdirs()
        if (!platformWriteFile(path, text)) throw IOException("can't write $path")
    }

    val isFile: Boolean get() = platformIsFile(path)

    fun readBytes(): ByteArray = platformReadBytes(path) ?: throw IOException("can't read $path")

    fun writeBytes(bytes: ByteArray) {
        if (!platformWriteBytes(path, bytes)) throw IOException("can't write $path")
    }

    /** Takes the place of a file already at [target], as `rename` does. */
    fun renameTo(target: File): Boolean = platformRename(path, target.path)

    fun deleteRecursively(): Boolean = platformDeleteRecursively(path)

    fun resolve(child: String): File = File(this, child)

    fun listFiles(filter: (File) -> Boolean = { true }): Array<File>? =
        platformListDirectory(path)?.map { File(this, it) }?.filter(filter)?.toTypedArray()

    override fun toString(): String = path
}

internal expect fun platformFileExists(path: String): Boolean

internal expect fun platformMakeDirectories(path: String): Boolean

internal expect fun platformDeleteFile(path: String): Boolean

internal expect fun platformReadFile(path: String): String?

internal expect fun platformIsFile(path: String): Boolean

internal expect fun platformReadBytes(path: String): ByteArray?

internal expect fun platformWriteBytes(path: String, bytes: ByteArray): Boolean

internal expect fun platformRename(from: String, to: String): Boolean

internal expect fun platformDeleteRecursively(path: String): Boolean

/** The names in a directory, or null when it isn't one. */
internal expect fun platformListDirectory(path: String): List<String>?

/** Replaces the file in one step, so a crash never leaves half a store behind. */
internal expect fun platformWriteFile(path: String, text: String): Boolean

/** `java.io.OutputStream`: the stores only ever write their whole JSON at once. */
class OutputStream internal constructor() {
    private val bytes = ArrayList<ByteArray>()

    fun write(data: ByteArray) {
        bytes += data
    }

    fun flush() = Unit

    internal fun text(): String = bytes.fold(ByteArray(0)) { all, part -> all + part }.decodeToString()
}

/** `android.content.Context`: on the Mac, only where the app keeps its files. */
class Context(val filesDir: File) {
    val applicationContext: Context get() = this

    /** The Mac has no memory-trim callbacks; FlowNeuro saves on its own timer instead. */
    @Suppress("UNUSED_PARAMETER")
    fun registerComponentCallbacks(callbacks: ComponentCallbacks2) = Unit

    @Suppress("UNUSED_PARAMETER")
    fun unregisterComponentCallbacks(callbacks: ComponentCallbacks2) = Unit
}

/** `android.content.ComponentCallbacks2`. */
interface ComponentCallbacks2 {
    fun onTrimMemory(level: Int)

    fun onConfigurationChanged(newConfig: Configuration)

    fun onLowMemory()

    companion object {
        const val TRIM_MEMORY_UI_HIDDEN = 20
    }
}

/** `android.content.res.Configuration`. */
class Configuration

/** `androidx.datastore.core.Serializer`. */
interface Serializer<T> {
    val defaultValue: T

    suspend fun readFrom(input: InputStream): T

    suspend fun writeTo(t: T, output: OutputStream)
}

/** `androidx.datastore.core.CorruptionException`. */
class CorruptionException(message: String, cause: Throwable? = null) : Exception(message, cause)

/** What to put in place of a file that can't be read. */
class ReplaceFileCorruptionHandler<T>(val produceNewData: (CorruptionException) -> T)

/** `androidx.datastore.core.DataStore`: one file, read once, written whole on each update. */
interface DataStore<T> {
    val data: Flow<T>

    suspend fun updateData(transform: suspend (t: T) -> T): T
}

object DataStoreFactory {
    fun <T> create(
        serializer: Serializer<T>,
        corruptionHandler: ReplaceFileCorruptionHandler<T>? = null,
        // Android's stores name where they write; this one writes on the caller's coroutine.
        @Suppress("UNUSED_PARAMETER") scope: kotlinx.coroutines.CoroutineScope? = null,
        produceFile: () -> File,
    ): DataStore<T> = FileDataStore(serializer, corruptionHandler, produceFile)
}

private class FileDataStore<T>(
    private val serializer: Serializer<T>,
    private val corruptionHandler: ReplaceFileCorruptionHandler<T>?,
    produceFile: () -> File,
) : DataStore<T> {
    private val file by lazy(produceFile)
    private val mutex = Mutex()
    private val state = MutableStateFlow<Box<T>?>(null)

    private class Box<T>(val value: T)

    private suspend fun current(): T {
        state.value?.let { return it.value }
        val text = if (file.exists()) platformReadFile(file.path) else null
        val value =
            try {
                if (text == null) serializer.defaultValue else serializer.readFrom(InputStream(text))
            } catch (e: CorruptionException) {
                corruptionHandler?.produceNewData?.invoke(e) ?: throw e
            }
        state.value = Box(value)
        return value
    }

    override val data: Flow<T> =
        kotlinx.coroutines.flow.flow {
            mutex.withLock { current() }
            emitAll(state.filterNotNull())
        }.let { flow -> kotlinx.coroutines.flow.flow { flow.collect { emit(it.value) } } }

    override suspend fun updateData(transform: suspend (t: T) -> T): T =
        mutex.withLock {
            val old = current()
            val new = transform(old)
            if (new != old) {
                val out = OutputStream()
                serializer.writeTo(new, out)
                file.writeText(out.text())
                state.value = Box(new)
            }
            new
        }
}

private suspend fun <T> kotlinx.coroutines.flow.FlowCollector<T>.emitAll(flow: Flow<T>) = flow.collect { emit(it) }

/** `androidx.core.util.AtomicFile`: write to a buffer, then replace the file in one step. */
class AtomicFile(val baseFile: File) {
    fun readFully(): ByteArray = baseFile.readText().encodeToByteArray()

    fun startWrite(): OutputStream = OutputStream()

    fun finishWrite(stream: OutputStream) = baseFile.writeText(stream.text())

    @Suppress("UNUSED_PARAMETER")
    fun failWrite(stream: OutputStream) = Unit
}

/** `java.io.ByteArrayOutputStream`. */
class ByteArrayOutputStream(initial: Int = 32) {
    private var bytes = ByteArray(maxOf(initial, 16))
    private var count = 0

    private fun reserve(extra: Int) {
        if (count + extra > bytes.size) bytes = bytes.copyOf(maxOf(bytes.size * 2, count + extra))
    }

    fun write(byte: Int) {
        reserve(1)
        bytes[count++] = byte.toByte()
    }

    fun write(data: ByteArray) = write(data, 0, data.size)

    fun write(data: ByteArray, offset: Int, length: Int) {
        reserve(length)
        data.copyInto(bytes, count, offset, offset + length)
        count += length
    }

    fun size(): Int = count

    fun reset() {
        count = 0
    }

    fun toByteArray(): ByteArray = bytes.copyOf(count)
}

/** `java.nio.charset.CodingErrorAction`; the patched callers decode strictly with Kotlin instead. */
object CodingErrorAction {
    val REPORT = Any()
}
