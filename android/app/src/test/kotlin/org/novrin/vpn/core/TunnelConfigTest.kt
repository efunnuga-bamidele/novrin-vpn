package org.novrin.vpn.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class TunnelConfigTest {
    private fun profile(peer: String) = (WgConf.parse("Home", Fixtures.conf(peer = peer)) as ConfResult.Imported).profile
    private val pub = Fixtures.newKey()

    @Test
    fun `the profile's own Interface and Peer, with the resolved endpoint`() {
        val key = Fixtures.newKey()
        val psk = Fixtures.newKey()
        val p = (WgConf.parse("Home", Fixtures.conf(key, "MTU = 1380", "PublicKey = $pub\nPresharedKey = $psk\nAllowedIPs = 10.8.0.0/24\nEndpoint = home.example.net:443\nPersistentKeepalive = 25")) as ConfResult.Imported).profile
        assertEquals(
            "[Interface]\nPrivateKey = $key\nAddress = 10.8.0.2/24\nDNS = 10.8.0.1\nMTU = 1380\n\n" +
                "[Peer]\nPublicKey = $pub\nPresharedKey = $psk\nAllowedIPs = 10.8.0.0/24\nEndpoint = 203.0.113.7:443\nPersistentKeepalive = 25\n",
            TunnelConfig.build(p, "203.0.113.7"),
        )
    }

    @Test
    fun `a full-tunnel peer also takes all IPv6 into the tunnel`() {
        val p = profile("PublicKey = $pub\nAllowedIPs = 0.0.0.0/0\nEndpoint = home.example.net:51820")
        assertTrue(TunnelConfig.build(p).contains("\nAllowedIPs = 0.0.0.0/0, ::/0\n"))
        val both = profile("PublicKey = $pub\nAllowedIPs = 0.0.0.0/0, ::/0\nEndpoint = home.example.net:51820")
        assertTrue(TunnelConfig.build(both).contains("\nAllowedIPs = 0.0.0.0/0, ::/0\n"))
        val split = profile("PublicKey = $pub\nAllowedIPs = 192.168.1.0/24\nEndpoint = home.example.net:51820")
        assertTrue(TunnelConfig.build(split).contains("\nAllowedIPs = 192.168.1.0/24\n"))
    }

    @Test
    fun `an IPv6 endpoint is written in brackets`() {
        val p = profile("PublicKey = $pub\nAllowedIPs = 0.0.0.0/0\nEndpoint = home.example.net:51820")
        assertTrue(TunnelConfig.build(p, "2001:db8::7").contains("\nEndpoint = [2001:db8::7]:51820\n"))
    }
}
