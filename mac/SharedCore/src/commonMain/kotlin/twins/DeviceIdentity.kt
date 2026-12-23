package io.github.aedev.flow.sync.identity

import io.github.aedev.flow.shared.compat.File
import io.github.aedev.flow.shared.compat.System
import kotlin.random.Random

/**
 * Twin of Android's DeviceIdentity, for the parts the change tracker uses: this install's id and the
 * clock its edits are stamped with, which never falls behind a stamp it has applied.
 */
class DeviceIdentity(private val directory: File) {
    private val idFile = File(directory, "sync_device_id")
    private val clockFile = File(directory, "sync_clock_ms")

    fun deviceId(): String {
        if (!idFile.exists()) idFile.writeText(Random.nextBytes(16).joinToString("") { (it.toInt() and 0xff).toString(16).padStart(2, '0') })
        return idFile.readText()
    }

    fun hlcNode(): String = Hlc.nodeFromDeviceId(deviceId())

    private fun seen(): Long = if (clockFile.exists()) clockFile.readText().toLongOrNull() ?: 0L else 0L

    fun editTime(): Long {
        val seen = seen()
        return maxOf(System.currentTimeMillis(), if (seen < Long.MAX_VALUE) seen + 1 else seen)
    }

    fun observe(physicalMs: Long) {
        if (physicalMs > seen()) clockFile.writeText(physicalMs.toString())
    }
}
