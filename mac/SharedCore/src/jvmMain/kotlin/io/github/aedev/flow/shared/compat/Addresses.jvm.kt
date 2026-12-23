package io.github.aedev.flow.shared.compat

internal actual fun platformNetworkInterfaces(): List<NetworkInterface>? =
    java.net.NetworkInterface.getNetworkInterfaces()?.toList()?.map { nif ->
        NetworkInterface(
            nif.name,
            nif.isUp,
            nif.isLoopback,
            nif.inetAddresses.toList().filterIsInstance<java.net.Inet4Address>().map { Inet4Address(it.address) },
        )
    }
