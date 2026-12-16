package org.novrin.vpn.core

/**
 * The WireGuard config for one profile: its own [Interface] and [Peer], the Endpoint replaced by
 * the address the caller resolved. When the peer takes all IPv4 (0.0.0.0/0), ::/0 is added too:
 * on Android, IPv6 not routed into the tunnel would leave the phone outside it. The text holds
 * the private key: hand it to com.wireguard.config.Config.parse, never to a log.
 */
object TunnelConfig {
    const val ALL_V4 = "0.0.0.0/0"
    const val ALL_V6 = "::/0"

    fun allowedIps(allowed: List<String>): List<String> =
        if (ALL_V4 in allowed && ALL_V6 !in allowed) allowed + ALL_V6 else allowed

    /** [endpoint]: the server's address when the caller has resolved it (an IPv6 one gets brackets). */
    fun build(profile: Profile, endpoint: String = profile.endpointHost): String =
        profile.copy(allowedIps = allowedIps(profile.allowedIps), endpointHost = endpoint).encode()
}
