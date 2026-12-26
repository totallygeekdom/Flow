package io.github.aedev.flow.shared.compat

import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.usePinned
import platform.Foundation.NSBundle
import platform.Foundation.NSData
import platform.Foundation.dataWithContentsOfFile
import platform.posix.memcpy

/** The app bundles app/src/main/resources/neuro as a folder (see mac/project.yml). */
@OptIn(ExperimentalForeignApi::class)
internal actual fun platformResourceBytes(path: String): ByteArray? {
    val root = NSBundle.mainBundle.resourcePath ?: return null
    val data = NSData.dataWithContentsOfFile("$root/$path") ?: return null
    val bytes = ByteArray(data.length.toInt())
    if (bytes.isNotEmpty()) bytes.usePinned { memcpy(it.addressOf(0), data.bytes, data.length) }
    return bytes
}
