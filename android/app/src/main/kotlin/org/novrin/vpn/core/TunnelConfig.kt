package org.novrin.vpn.core

/**
 * The WireGuard config for one location, as the desktop's surfshark_auto writes it: the saved
 * [Interface] (PrivateKey, Address, DNS), then one [Peer] with the location's PublicKey,
 * AllowedIPs 0.0.0.0/0 and Endpoint SERVER:51820; no PersistentKeepalive. The text holds the
 * private key: hand it to com.wireguard.config.Config.parse, never to a log.
 */
object TunnelConfig {
    const val PORT = 51820
    const val ALLOWED_IPS = "0.0.0.0/0"

    fun build(key: SurfsharkKey, location: Location): String =
        key.encode() + "\n[Peer]\nPublicKey = ${location.publicKey}\nAllowedIPs = $ALLOWED_IPS\nEndpoint = ${location.host}:$PORT\n"
}
