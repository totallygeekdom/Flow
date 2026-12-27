package io.github.aedev.flow.shared.compat

/** `java.net.InetAddress`, for IP literals only: it never looks a name up. */
sealed class InetAddress(val address: ByteArray) {
    abstract val isLoopbackAddress: Boolean

    protected fun byte(at: Int): Int = address[at].toInt() and 0xff

    companion object {
        fun getByName(host: String): InetAddress =
            if (':' in host) parseIpv6(host) else Inet4Address(parseIpv4(host) ?: throw UnknownHostException(host))
    }
}

class Inet4Address internal constructor(address: ByteArray) : InetAddress(address) {
    val hostAddress: String get() = address.joinToString(".") { (it.toInt() and 0xff).toString() }

    override val isLoopbackAddress: Boolean get() = byte(0) == 127

    /** The private ranges 10/8, 172.16/12 and 192.168/16. */
    val isSiteLocalAddress: Boolean
        get() = byte(0) == 10 || (byte(0) == 172 && byte(1) in 16..31) || (byte(0) == 192 && byte(1) == 168)

    val isLinkLocalAddress: Boolean get() = byte(0) == 169 && byte(1) == 254
}

class Inet6Address internal constructor(address: ByteArray) : InetAddress(address) {
    override val isLoopbackAddress: Boolean get() = address.dropLast(1).all { it == 0.toByte() } && byte(15) == 1
}

private fun parseIpv4(text: String): ByteArray? {
    val parts = text.split('.').map { part -> part.takeIf { it.length in 1..3 && it.all { c -> c in '0'..'9' } }?.toInt() ?: return null }
    return parts.takeIf { it.size == 4 && it.all { n -> n <= 255 } }?.let { ByteArray(4) { i -> it[i].toByte() } }
}

/** RFC 4291, section 2.2. Like Java, an IPv4-mapped address comes back as the IPv4 one. */
private fun parseIpv6(host: String): InetAddress {
    val halves = host.split("::")
    if (halves.size > 2) throw UnknownHostException(host)

    fun bytes(half: String): List<Byte> {
        if (half.isEmpty()) return emptyList()
        val groups = half.split(':')
        return groups.flatMapIndexed { i, group ->
            if ('.' in group && i == groups.lastIndex) return@flatMapIndexed parseIpv4(group)?.toList() ?: throw UnknownHostException(host)
            val value = group.takeIf { it.length in 1..4 }?.toIntOrNull(16)?.takeIf { it >= 0 } ?: throw UnknownHostException(host)
            listOf((value shr 8).toByte(), value.toByte())
        }
    }
    // An IPv4 tail can only end the whole address.
    if (halves.size == 2 && '.' in halves[0]) throw UnknownHostException(host)
    val head = bytes(halves[0])
    val tail = halves.getOrNull(1)?.let(::bytes).orEmpty()
    val gap = 16 - head.size - tail.size
    if (if (halves.size == 2) gap < 2 else gap != 0) throw UnknownHostException(host)
    val address = (head + List(gap) { 0.toByte() } + tail).toByteArray()
    val mapped = address.take(10).all { it == 0.toByte() } && address[10] == (-1).toByte() && address[11] == (-1).toByte()
    return if (mapped) Inet4Address(address.copyOfRange(12, 16)) else Inet6Address(address)
}

/** `java.net.NetworkInterface`, for the addresses a pairing code lists. Only IPv4 is reported. */
class NetworkInterface internal constructor(
    val name: String,
    val isUp: Boolean,
    val isLoopback: Boolean,
    val inetAddresses: List<InetAddress>,
) {
    companion object {
        fun getNetworkInterfaces(): List<NetworkInterface>? = platformNetworkInterfaces()
    }
}

internal expect fun platformNetworkInterfaces(): List<NetworkInterface>?
