package org.novrin.vpn.core

import java.security.SecureRandom
import java.util.Base64

/** Test-only key material: random bytes made here, never a real key. */
object Fixtures {
    fun newKey(): String = ByteArray(32).also { SecureRandom().nextBytes(it) }.let { Base64.getEncoder().encodeToString(it) }

    fun serversJson(): String =
        Fixtures::class.java.getResource("/servers.json")?.readText() ?: error("servers.json fixture missing")

    fun conf(key: String, extraInterface: String = "", peer: String = "Endpoint = us-nyc.prod.surfshark.com:51820") = """
        |[Interface]
        |PrivateKey = $key
        |Address = 10.14.0.2/16
        |DNS = 162.252.172.57, 149.154.159.92
        |$extraInterface
        |[Peer]
        |PublicKey = ${newKey()}
        |AllowedIPs = 0.0.0.0/0
        |$peer
        |""".trimMargin()
}
