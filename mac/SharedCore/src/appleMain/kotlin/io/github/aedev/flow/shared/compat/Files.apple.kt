package io.github.aedev.flow.shared.compat

import kotlinx.cinterop.BetaInteropApi
import kotlinx.cinterop.ExperimentalForeignApi
import platform.Foundation.NSFileManager
import platform.Foundation.NSString
import platform.Foundation.NSUTF8StringEncoding
import platform.Foundation.create
import platform.Foundation.stringWithContentsOfFile
import platform.Foundation.writeToFile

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
