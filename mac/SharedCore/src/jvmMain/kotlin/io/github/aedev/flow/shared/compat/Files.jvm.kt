package io.github.aedev.flow.shared.compat

import java.nio.file.Files
import java.nio.file.Paths
import java.nio.file.StandardCopyOption

internal actual fun platformFileExists(path: String): Boolean = java.io.File(path).exists()

internal actual fun platformMakeDirectories(path: String): Boolean = java.io.File(path).mkdirs()

internal actual fun platformDeleteFile(path: String): Boolean = java.io.File(path).delete()

internal actual fun platformReadFile(path: String): String? = java.io.File(path).takeIf { it.isFile }?.readText()

internal actual fun platformWriteFile(path: String, text: String): Boolean =
    runCatching {
        val target = Paths.get(path)
        val temp = Files.createTempFile(target.parent, target.fileName.toString(), ".tmp")
        Files.writeString(temp, text)
        Files.move(temp, target, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE)
    }.isSuccess

internal actual fun platformListDirectory(path: String): List<String>? = java.io.File(path).list()?.toList()

internal actual fun platformIsFile(path: String): Boolean = java.io.File(path).isFile

internal actual fun platformReadBytes(path: String): ByteArray? = java.io.File(path).takeIf { it.isFile }?.readBytes()

internal actual fun platformWriteBytes(path: String, bytes: ByteArray): Boolean = runCatching { java.io.File(path).writeBytes(bytes) }.isSuccess

internal actual fun platformRename(from: String, to: String): Boolean = java.io.File(from).renameTo(java.io.File(to))

internal actual fun platformDeleteRecursively(path: String): Boolean = java.io.File(path).deleteRecursively()
