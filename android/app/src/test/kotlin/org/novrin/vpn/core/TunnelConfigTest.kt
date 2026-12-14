package org.novrin.vpn.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class TunnelConfigTest {
    @Test
    fun `the Interface comes from the imported file, the one Peer from the location`() {
        val key = Fixtures.newKey()
        val k = (SurfsharkConf.parse(Fixtures.conf(key)) as ConfResult.Imported).key
        val berlin = ServerList.parse(Fixtures.serversJson())!!.single { it.city == "Berlin" }
        assertEquals(
            "[Interface]\nPrivateKey = $key\nAddress = 10.14.0.2/16\nDNS = 162.252.172.57, 149.154.159.92\n\n" +
                "[Peer]\nPublicKey = ${berlin.publicKey}\nAllowedIPs = 0.0.0.0/0, ::/0\nEndpoint = de-ber-v2.prod.surfshark.com:51820\n",
            TunnelConfig.build(k, berlin),
        )
    }

    @Test
    fun `no DNS line when the file had none`() {
        val key = Fixtures.newKey()
        val k = SurfsharkKey(key, listOf("10.14.0.2/16"), emptyList())
        val loc = Location("A", "B", "", "a-b.prod.surfshark.com", "${"B".repeat(43)}=", 1.0)
        assertEquals(
            "[Interface]\nPrivateKey = $key\nAddress = 10.14.0.2/16\n\n[Peer]\nPublicKey = ${"B".repeat(43)}=\n" +
                "AllowedIPs = 0.0.0.0/0, ::/0\nEndpoint = a-b.prod.surfshark.com:51820\n",
            TunnelConfig.build(k, loc),
        )
    }

    @Test
    fun `a resolved endpoint replaces the host name, an IPv6 one in brackets`() {
        val k = SurfsharkKey(Fixtures.newKey(), listOf("10.14.0.2/16"), emptyList())
        val loc = Location("A", "B", "", "a-b.prod.surfshark.com", "${"B".repeat(43)}=", 1.0)
        org.junit.jupiter.api.Assertions.assertTrue(TunnelConfig.build(k, loc, "203.0.113.7").endsWith("Endpoint = 203.0.113.7:51820\n"))
        org.junit.jupiter.api.Assertions.assertTrue(TunnelConfig.build(k, loc, "2001:db8::7").endsWith("Endpoint = [2001:db8::7]:51820\n"))
    }
}
