package org.novrin.vpn.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test

class WgConfTest {
    private val pub = Fixtures.newKey()
    private fun peer(endpoint: String = "home.example.net:51820", extra: String = "") =
        "PublicKey = $pub\nAllowedIPs = 0.0.0.0/0\nEndpoint = $endpoint\n$extra"
    private fun ok(text: String, name: String = "Home") = (WgConf.parse(name, text) as ConfResult.Imported).profile
    private fun problem(text: String, name: String = "Home") = (WgConf.parse(name, text) as ConfResult.Rejected).problem

    @Test
    fun `a home server profile with a host name endpoint`() {
        val key = Fixtures.newKey()
        val p = ok(Fixtures.conf(key, peer = peer()))
        assertEquals("Home", p.name)
        assertEquals(key, p.privateKey)
        assertEquals(listOf("10.8.0.2/24"), p.addresses)
        assertEquals(listOf("10.8.0.1"), p.dns)
        assertEquals(pub, p.publicKey)
        assertEquals(listOf("0.0.0.0/0"), p.allowedIps)
        assertEquals("home.example.net", p.endpointHost)
        assertEquals(51820, p.endpointPort)
        assertNull(p.presharedKey)
        assertNull(p.mtu)
        assertNull(p.keepalive)
    }

    @Test
    fun `any port, an IPv4 or a bracketed IPv6 endpoint`() {
        assertEquals("203.0.113.7" to 443, ok(Fixtures.conf(peer = peer("203.0.113.7:443"))).let { it.endpointHost to it.endpointPort })
        assertEquals("2001:db8::1" to 1, ok(Fixtures.conf(peer = peer("[2001:db8::1]:1"))).let { it.endpointHost to it.endpointPort })
        assertEquals(65535, ok(Fixtures.conf(peer = peer("home.example.net:65535"))).endpointPort)
        assertEquals("[2001:db8::1]:1", ok(Fixtures.conf(peer = peer("[2001:db8::1]:1"))).endpoint)
    }

    @Test
    fun `bad endpoints are refused`() {
        for (e in listOf("home.example.net", "home.example.net:0", "home.example.net:65536", "2001:db8::1:51820", "[2001:db8::zz]:51820", "[]:5", ":51820", "bad_host:51820", "1.2.3:51820")) {
            assertEquals(ConfProblem.BAD_ENDPOINT, problem(Fixtures.conf(peer = peer(e))), e)
        }
        assertEquals(ConfProblem.BAD_ENDPOINT, problem(Fixtures.conf(peer = "PublicKey = $pub\nAllowedIPs = 0.0.0.0/0\n")))
    }

    @Test
    fun `PresharedKey, MTU and PersistentKeepalive are kept`() {
        val psk = Fixtures.newKey()
        val p = ok(Fixtures.conf(extraInterface = "MTU = 1380", peer = peer(extra = "PresharedKey = $psk\nPersistentKeepalive = 25")))
        assertEquals(psk, p.presharedKey)
        assertEquals(1380, p.mtu)
        assertEquals(25, p.keepalive)
        assertEquals(p, ok(p.encode()))
    }

    @Test
    fun `missing or bad parts each have their own problem`() {
        assertEquals(ConfProblem.NOT_WIREGUARD, problem("hello"))
        assertEquals(ConfProblem.BAD_KEY, problem(Fixtures.conf(key = "nope")))
        assertEquals(ConfProblem.BAD_KEY, problem(Fixtures.conf(key = "A".repeat(43) + "B")))
        assertEquals(ConfProblem.NO_PEER, problem(Fixtures.conf(peer = "").substringBefore("[Peer]")))
        assertEquals(ConfProblem.BAD_PUBLIC_KEY, problem(Fixtures.conf(peer = "PublicKey = x\nAllowedIPs = 0.0.0.0/0\nEndpoint = a.b:1")))
        assertEquals(ConfProblem.BAD_PUBLIC_KEY, problem(Fixtures.conf(peer = "AllowedIPs = 0.0.0.0/0\nEndpoint = a.b:1")))
        assertEquals(ConfProblem.BAD_PRESHARED_KEY, problem(Fixtures.conf(peer = peer(extra = "PresharedKey = short"))))
        assertEquals(ConfProblem.BAD_ALLOWED_IPS, problem(Fixtures.conf(peer = "PublicKey = $pub\nAllowedIPs = everything\nEndpoint = a.b:1")))
        assertEquals(ConfProblem.BAD_KEEPALIVE, problem(Fixtures.conf(peer = peer(extra = "PersistentKeepalive = -1"))))
        assertEquals(ConfProblem.BAD_MTU, problem(Fixtures.conf(extraInterface = "MTU = 100")))
        assertEquals(ConfProblem.BAD_DNS, problem(Fixtures.conf(dns = "dns.example")))
    }

    @Test
    fun `more than one peer is refused, not cut down to the first`() {
        val other = Fixtures.newKey()
        val text = Fixtures.conf(peer = peer()) + "\n[Peer]\nPublicKey = $other\nAllowedIPs = 10.0.0.0/8\nEndpoint = other.example:1\n"
        assertEquals(ConfProblem.MULTIPLE_PEERS, problem(text))
    }

    @Test
    fun `a leading UTF-8 BOM is dropped, from text and from a file's bytes`() {
        val text = Fixtures.conf(peer = peer())
        assertEquals(ok(text), ok("\uFEFF" + text))
        val bytes = byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte()) + text.toByteArray()
        assertEquals(text, WgConf.decode(bytes))
    }

    @Test
    fun `inline comments are dropped the way wg-quick drops them, section lines included`() {
        val key = Fixtures.newKey()
        val text = "[Interface] # phone\nPrivateKey = $key # mine\nAddress = 10.8.0.2/24#tunnel\n\n" +
            "[Peer] # home\nPublicKey = $pub\t# server\nAllowedIPs = 0.0.0.0/0, ::/0 # all\nEndpoint = home.example.net:51820 # router\n"
        val p = ok(text)
        assertEquals(key, p.privateKey)
        assertEquals(listOf("10.8.0.2/24"), p.addresses)
        assertEquals(pub, p.publicKey)
        assertEquals(listOf("0.0.0.0/0", "::/0"), p.allowedIps)
        assertEquals("home.example.net" to 51820, p.endpointHost to p.endpointPort)
    }

    @Test
    fun `CRLF line ends read the same as LF, comments included`() {
        val text = Fixtures.conf(peer = peer(extra = "PersistentKeepalive = 25 # keep the NAT open"))
        assertEquals(ok(text), ok(text.replace("\n", "\r\n")))
        assertEquals(25, ok(text.replace("\n", "\r\n")).keepalive)
    }

    @Test
    fun `an oversize file is refused before it is read`() {
        assertEquals(ConfProblem.TOO_LARGE, problem(Fixtures.conf(peer = peer()) + "#" + "x".repeat(WgConf.MAX_BYTES)))
    }

    @Test
    fun `names are 1-48 of letters, digits, dot, dash, underscore, defaulting from the file name`() {
        assertEquals(ConfProblem.BAD_NAME, problem(Fixtures.conf(), name = ""))
        assertEquals(ConfProblem.BAD_NAME, problem(Fixtures.conf(), name = "a b"))
        assertEquals(ConfProblem.BAD_NAME, problem(Fixtures.conf(), name = "x".repeat(49)))
        assertEquals("x".repeat(48), ok(Fixtures.conf(), name = "x".repeat(48)).name)
        assertEquals("home-server", WgConf.nameFrom("home-server.conf"))
        assertEquals("My-phone", WgConf.nameFrom("My phone.conf"))
        assertEquals("Home", WgConf.nameFrom(null))
        assertEquals("Home", WgConf.nameFrom("🙂.conf"))
    }

    @Test
    fun `toString never shows the private or preshared key`() {
        val key = Fixtures.newKey()
        val psk = Fixtures.newKey()
        val p = ok(Fixtures.conf(key, peer = peer(extra = "PresharedKey = $psk")))
        assertFalse(p.toString().contains(key))
        assertFalse(p.toString().contains(psk))
        assertFalse(p.toString().contains(key.take(12)))
    }
}
