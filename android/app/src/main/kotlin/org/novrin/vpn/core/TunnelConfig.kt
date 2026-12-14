package org.novrin.vpn.core

/**
 * The WireGuard config for one location, as the desktop's surfshark_auto writes it: the saved
 * [Interface] (PrivateKey, Address, DNS), then one [Peer] with the location's PublicKey,
 * AllowedIPs 0.0.0.0/0 and ::/0, and Endpoint SERVER:51820; no PersistentKeepalive. ::/0 differs
 * from the desktop: on Android, IPv6 not routed into the tunnel would leave the phone outside it,
 * while routed into an IPv4-only peer it is dropped. The text holds the private key: hand it to
 * com.wireguard.config.Config.parse, never to a log.
 */
object TunnelConfig {
    const val PORT = 51820
    const val ALLOWED_IPS = "0.0.0.0/0, ::/0"

    /** [endpoint]: the server's address when the caller has resolved it (an IPv6 one gets brackets). */
    fun build(key: SurfsharkKey, location: Location, endpoint: String = location.host): String {
        val host = if (':' in endpoint) "[$endpoint]" else endpoint
        return key.encode() + "\n[Peer]\nPublicKey = ${location.publicKey}\nAllowedIPs = $ALLOWED_IPS\nEndpoint = $host:$PORT\n"
    }
}
