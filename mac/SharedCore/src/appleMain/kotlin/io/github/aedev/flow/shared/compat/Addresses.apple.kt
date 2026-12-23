package io.github.aedev.flow.shared.compat

import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.alloc
import kotlinx.cinterop.allocPointerTo
import kotlinx.cinterop.memScoped
import kotlinx.cinterop.pointed
import kotlinx.cinterop.ptr
import kotlinx.cinterop.reinterpret
import kotlinx.cinterop.toKString
import kotlinx.cinterop.value
import platform.darwin.freeifaddrs
import platform.darwin.getifaddrs
import platform.darwin.ifaddrs
import platform.posix.AF_INET
import platform.posix.IFF_LOOPBACK
import platform.posix.IFF_UP
import platform.posix.sockaddr_in

/** One entry per address, as `getifaddrs` lists them. */
@OptIn(ExperimentalForeignApi::class)
internal actual fun platformNetworkInterfaces(): List<NetworkInterface>? =
    memScoped {
        val head = allocPointerTo<ifaddrs>()
        if (getifaddrs(head.ptr) != 0) return null
        val found = ArrayList<NetworkInterface>()
        var next = head.value
        while (next != null) {
            val entry = next.pointed
            val address = entry.ifa_addr
            val name = entry.ifa_name?.toKString().orEmpty()
            if (address != null && address.pointed.sa_family.toInt() == AF_INET) {
                // Held in network order, so the low byte of this little-endian read is the first one.
                val raw = address.reinterpret<sockaddr_in>().pointed.sin_addr.s_addr
                val bytes = ByteArray(4) { (raw shr (8 * it)).toByte() }
                val flags = entry.ifa_flags.toInt()
                found += NetworkInterface(name, flags and IFF_UP != 0, flags and IFF_LOOPBACK != 0, listOf(Inet4Address(bytes)))
            }
            next = entry.ifa_next
        }
        freeifaddrs(head.value)
        found
    }
