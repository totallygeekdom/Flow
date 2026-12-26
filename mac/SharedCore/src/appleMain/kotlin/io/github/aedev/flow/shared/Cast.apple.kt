@file:OptIn(ExperimentalForeignApi::class)

package io.github.aedev.flow.shared

import io.github.aedev.flow.player.dlna.LocalIpv4
import kotlinx.cinterop.ExperimentalForeignApi
import kotlinx.cinterop.addressOf
import kotlinx.cinterop.alloc
import kotlinx.cinterop.allocPointerTo
import kotlinx.cinterop.convert
import kotlinx.cinterop.memScoped
import kotlinx.cinterop.pointed
import kotlinx.cinterop.ptr
import kotlinx.cinterop.reinterpret
import kotlinx.cinterop.sizeOf
import kotlinx.cinterop.toKString
import kotlinx.cinterop.usePinned
import kotlinx.cinterop.value
import platform.darwin.freeifaddrs
import platform.darwin.getifaddrs
import platform.darwin.ifaddrs
import platform.darwin.inet_addr
import platform.posix.AF_INET
import platform.posix.IFF_LOOPBACK
import platform.posix.IFF_MULTICAST
import platform.posix.IFF_UP
import platform.posix.IPPROTO_IP
import platform.posix.IP_MULTICAST_IF
import platform.posix.SOCK_DGRAM
import platform.posix.SOL_SOCKET
import platform.posix.SO_RCVTIMEO
import platform.posix.bind
import platform.posix.close
import platform.posix.in_addr
import platform.posix.memset
import platform.posix.recv
import platform.posix.sendto
import platform.posix.setsockopt
import platform.posix.sockaddr
import platform.posix.sockaddr_in
import platform.posix.socket
import platform.posix.timeval

internal actual fun localIpv4Addresses(): List<LocalIpv4> =
    memScoped {
        val head = allocPointerTo<ifaddrs>()
        if (getifaddrs(head.ptr) != 0) return@memScoped emptyList()
        try {
            val found = mutableListOf<LocalIpv4>()
            var next = head.value
            while (next != null) {
                val entry = next.pointed
                next = entry.ifa_next
                val address = entry.ifa_addr ?: continue
                if (address.pointed.sa_family.toInt() != AF_INET) continue
                val ip = address.reinterpret<sockaddr_in>().pointed.sin_addr.s_addr
                val mask = entry.ifa_netmask?.reinterpret<sockaddr_in>()?.pointed?.sin_addr?.s_addr ?: 0u
                val flags = entry.ifa_flags.toInt()
                found +=
                    LocalIpv4(
                        interfaceName = entry.ifa_name?.toKString().orEmpty(),
                        // Network byte order: the first number is the lowest byte.
                        ip = (0..3).joinToString(".") { ((ip shr (it * 8)) and 0xFFu).toString() },
                        prefixLength = mask.countOneBits(),
                        up = flags and IFF_UP != 0,
                        loopback = flags and IFF_LOOPBACK != 0,
                        multicast = flags and IFF_MULTICAST != 0,
                    )
            }
            found
        } finally {
            freeifaddrs(head.value)
        }
    }

internal actual class SsdpSocket actual constructor(interfaceName: String?, ip: String?) {
    private val descriptor = socket(AF_INET, SOCK_DGRAM, 0)
    private val buffer = ByteArray(4096)

    init {
        check(descriptor >= 0) { "No UDP socket" }
        if (ip != null) {
            memScoped {
                val local = address(ip, 0)
                bind(descriptor, local.ptr.reinterpret<sockaddr>(), sizeOf<sockaddr_in>().convert())
                // Binding alone leaves multicast on the default route.
                val outgoing = alloc<in_addr>()
                outgoing.s_addr = inet_addr(ip)
                setsockopt(descriptor, IPPROTO_IP, IP_MULTICAST_IF, outgoing.ptr, sizeOf<in_addr>().convert())
            }
        }
    }

    private fun kotlinx.cinterop.MemScope.address(host: String, port: Int): sockaddr_in {
        val address = alloc<sockaddr_in>()
        memset(address.ptr, 0, sizeOf<sockaddr_in>().convert())
        address.sin_family = AF_INET.convert()
        address.sin_port = (((port and 0xFF) shl 8) or (port shr 8)).toUShort()
        address.sin_addr.s_addr = inet_addr(host)
        return address
    }

    actual fun send(data: ByteArray, host: String, port: Int) {
        memScoped {
            val target = address(host, port)
            val sent =
                data.usePinned {
                    sendto(descriptor, it.addressOf(0), data.size.convert(), 0, target.ptr.reinterpret<sockaddr>(), sizeOf<sockaddr_in>().convert())
                }
            // macOS refuses this when the app isn't allowed on the local network.
            check(sent >= 0) { "SSDP search couldn't be sent" }
        }
    }

    actual fun receive(timeoutMillis: Int): String? {
        memScoped {
            val timeout = alloc<timeval>()
            timeout.tv_sec = (timeoutMillis / 1000).convert()
            timeout.tv_usec = ((timeoutMillis % 1000) * 1000).convert()
            setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, timeout.ptr, sizeOf<timeval>().convert())
        }
        val length = buffer.usePinned { recv(descriptor, it.addressOf(0), buffer.size.convert(), 0).toInt() }
        return if (length > 0) buffer.decodeToString(0, length) else null
    }

    actual fun close() {
        close(descriptor)
    }
}
