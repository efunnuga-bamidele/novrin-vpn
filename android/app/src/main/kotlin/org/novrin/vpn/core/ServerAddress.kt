package org.novrin.vpn.core

/** Which of a server name's addresses the tunnel uses. */
object ServerAddress {
    /**
     * The first IPv4 address, else the first address: Android lists IPv6 first on a dual-stack
     * network, and a home router that blocks inbound IPv6 would leave the tunnel dead. Null for none.
     */
    fun pick(addresses: List<String>): String? = addresses.firstOrNull { Ip.isV4(it) } ?: addresses.firstOrNull()
}
