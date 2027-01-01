package io.github.aedev.flow.shared

import io.github.aedev.flow.player.dlna.LocalIpv4
import java.net.DatagramPacket
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.MulticastSocket
import java.net.NetworkInterface
import java.net.SocketTimeoutException

internal actual fun localIpv4Addresses(): List<LocalIpv4> {
    val interfaces = runCatching { NetworkInterface.getNetworkInterfaces()?.toList() }.getOrNull().orEmpty()
    return interfaces.flatMap { nif ->
        val up = runCatching { nif.isUp }.getOrDefault(false)
        val loopback = runCatching { nif.isLoopback }.getOrDefault(true)
        val multicast = runCatching { nif.supportsMulticast() }.getOrDefault(false)
        nif.interfaceAddresses.mapNotNull { address ->
            val ip = (address.address as? Inet4Address)?.hostAddress ?: return@mapNotNull null
            LocalIpv4(nif.name, ip, address.networkPrefixLength.toInt(), up, loopback, multicast)
        }
    }
}

internal actual class SsdpSocket actual constructor(interfaceName: String?, ip: String?) {
    private val socket =
        ip?.let { MulticastSocket(InetSocketAddress(InetAddress.getByName(it), 0)) } ?: MulticastSocket(0)
    private val buffer = ByteArray(4096)

    init {
        interfaceName?.let { NetworkInterface.getByName(it) }?.let(socket::setNetworkInterface)
    }

    actual fun send(data: ByteArray, host: String, port: Int) {
        socket.send(DatagramPacket(data, data.size, InetAddress.getByName(host), port))
    }

    actual fun receive(timeoutMillis: Int): String? {
        socket.soTimeout = timeoutMillis
        val packet = DatagramPacket(buffer, buffer.size)
        return try {
            socket.receive(packet)
            String(packet.data, 0, packet.length, Charsets.UTF_8)
        } catch (_: SocketTimeoutException) {
            null
        }
    }

    actual fun close() = socket.close()
}
