package org.novrin.vpn.core

import java.security.SecureRandom
import java.util.Base64

/** Test-only key material: random bytes made here, never a real key. */
object Fixtures {
    fun newKey(): String = ByteArray(32).also { SecureRandom().nextBytes(it) }.let { Base64.getEncoder().encodeToString(it) }

    fun conf(
        key: String = newKey(),
        extraInterface: String = "",
        peer: String = "PublicKey = ${newKey()}\nAllowedIPs = 0.0.0.0/0\nEndpoint = home.example.net:51820",
        dns: String = "10.8.0.1",
    ) = "[Interface]\nPrivateKey = $key\nAddress = 10.8.0.2/24\nDNS = $dns\n$extraInterface\n\n[Peer]\n$peer\n"

    fun profile(name: String = "Home"): Profile = (WgConf.parse(name, conf()) as ConfResult.Imported).profile
}
