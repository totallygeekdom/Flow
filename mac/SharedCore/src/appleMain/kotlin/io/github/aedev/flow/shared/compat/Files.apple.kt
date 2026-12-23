package io.github.aedev.flow.shared.compat

import kotlinx.cinterop.BetaInteropApi
import kotlinx.cinterop.BooleanVar
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.alloc
import kotlinx.cinterop.memScoped
import kotlinx.cinterop.ptr
import kotlinx.cinterop.usePinned
import kotlinx.cinterop.value
import platform.Foundation.NSData
import platform.Foundation.NSFileManager
import platform.Foundation.NSString
import platform.Foundation.NSUTF8StringEncoding
import platform.Foundation.create
import platform.Foundation.dataWithContentsOfFile
import platform.Foundation.stringWithContentsOfFile
import platform.Foundation.writeToFile
import platform.posix.memcpy
import platform.posix.rename

internal actual fun platformFileExists(path: String): Boolean = NSFileManager.defaultManager.fileExistsAtPath(path)

@OptIn(ExperimentalForeignApi::class)
internal actual fun platformMakeDirectories(path: String): Boolean =
    NSFileManager.defaultManager.createDirectoryAtPath(path, withIntermediateDirectories = true, attributes = null, error = null)

@OptIn(ExperimentalForeignApi::class)
internal actual fun platformDeleteFile(path: String): Boolean = NSFileManager.defaultManager.removeItemAtPath(path, error = null)

@OptIn(BetaInteropApi::class, ExperimentalForeignApi::class)
internal actual fun platformReadFile(path: String): String? = NSString.stringWithContentsOfFile(path, NSUTF8StringEncoding, null)

@OptIn(BetaInteropApi::class, ExperimentalForeignApi::class)
internal actual fun platformWriteFile(path: String, text: String): Boolean =
    NSString.create(string = text).writeToFile(path, atomically = true, encoding = NSUTF8StringEncoding, error = null)

@OptIn(ExperimentalForeignApi::class)
internal actual fun platformListDirectory(path: String): List<String>? =
    NSFileManager.defaultManager.contentsOfDirectoryAtPath(path, error = null)?.map { it as String }

@OptIn(ExperimentalForeignApi::class)
internal actual fun platformIsFile(path: String): Boolean =
    memScoped {
        val directory = alloc<BooleanVar>()
        NSFileManager.defaultManager.fileExistsAtPath(path, isDirectory = directory.ptr) && !directory.value
    }

@OptIn(ExperimentalForeignApi::class)
internal actual fun platformReadBytes(path: String): ByteArray? {
    val data = NSData.dataWithContentsOfFile(path) ?: return null
    val bytes = ByteArray(data.length.toInt())
    if (bytes.isNotEmpty()) bytes.usePinned { memcpy(it.addressOf(0), data.bytes, data.length) }
    return bytes
}

@OptIn(BetaInteropApi::class, ExperimentalForeignApi::class)
internal actual fun platformWriteBytes(path: String, bytes: ByteArray): Boolean {
    val data =
        if (bytes.isEmpty()) NSData() else bytes.usePinned { NSData.create(bytes = it.addressOf(0), length = bytes.size.toULong()) }
    return data.writeToFile(path, atomically = false)
}

@OptIn(ExperimentalForeignApi::class)
internal actual fun platformRename(from: String, to: String): Boolean = rename(from, to) == 0

// Foundation's remove already takes a directory with everything in it.
internal actual fun platformDeleteRecursively(path: String): Boolean = platformDeleteFile(path)
