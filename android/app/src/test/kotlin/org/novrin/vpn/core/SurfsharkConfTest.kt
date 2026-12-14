package org.novrin.vpn.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Test

class SurfsharkConfTest {
    private val key = Fixtures.newKey()

    private fun imported(text: String) = (SurfsharkConf.parse(text) as ConfResult.Imported).key
    private fun problem(text: String) = (SurfsharkConf.parse(text) as ConfResult.Rejected).problem

    @Test
    fun `reads PrivateKey, Address and DNS from the Interface`() {
        val k = imported(Fixtures.conf(key))
        assertEquals(key, k.privateKey)
        assertEquals(listOf("10.14.0.2/16"), k.addresses)
        assertEquals(listOf("162.252.172.57", "149.154.159.92"), k.dns)
    }

    @Test
    fun `keys are case-insensitive, lines trimmed, CRLF and comments ignored, first value wins`() {
        val other = Fixtures.newKey()
        val text = "\t[Interface]\r\n# PrivateKey = nope\r\n; note\r\n privatekey=$key \r\nPrivateKey = $other\r\n" +
            "ADDRESS =10.14.0.2/16, fd00::2/128\r\nAddress = 10.99.0.1/32\r\n\r\n[Peer]\r\nEndpoint = 203.0.113.9:51820\r\n"
        val k = imported(text)
        assertEquals(key, k.privateKey)
        assertEquals(listOf("10.14.0.2/16", "fd00::2/128"), k.addresses)
        assertEquals(emptyList<String>(), k.dns)
    }

    @Test
    fun `no PrivateKey, or no Peer Endpoint, is not a WireGuard file`() {
        assertEquals(ConfProblem.NOT_WIREGUARD, problem("[Interface]\nAddress = 10.14.0.2/16\nDNS = 162.252.172.57\n"))
        assertEquals(ConfProblem.NOT_WIREGUARD, problem(Fixtures.conf(key, peer = "")))
        assertEquals(ConfProblem.NOT_WIREGUARD, problem(Fixtures.conf(key, peer = "Endpoint =")))
        // A PrivateKey outside [Interface] does not count.
        assertEquals(ConfProblem.NOT_WIREGUARD, problem("[Peer]\nPrivateKey = $key\nEndpoint = a.surfshark.com:51820\n"))
        assertEquals(ConfProblem.NOT_WIREGUARD, problem(""))
    }

    @Test
    fun `the Endpoint needs a port and a server address, as on the desktop`() {
        assertEquals(ConfProblem.ENDPOINT_NO_PORT, problem(Fixtures.conf(key, peer = "Endpoint = us-nyc.prod.surfshark.com")))
        assertEquals(ConfProblem.ENDPOINT_NO_PORT, problem(Fixtures.conf(key, peer = "Endpoint = host:51x")))
        assertEquals(ConfProblem.ENDPOINT_NO_PORT, problem(Fixtures.conf(key, peer = "Endpoint = host:123456")))
        assertEquals(ConfProblem.ENDPOINT_NOT_ADDRESS, problem(Fixtures.conf(key, peer = "Endpoint = -bad-:51820")))
        assertEquals(ConfProblem.ENDPOINT_NOT_ADDRESS, problem(Fixtures.conf(key, peer = "Endpoint = a b:51820")))
        imported(Fixtures.conf(key, peer = "Endpoint = [2001:db8::1]:51820"))
        imported(Fixtures.conf(key, peer = "Endpoint = 203.0.113.9:51820"))
    }

    @Test
    fun `several peers are accepted and the first Endpoint is checked, as on the desktop`() {
        imported(Fixtures.conf(key) + "\n[Peer]\nPublicKey = x\nEndpoint = not valid\n")
        assertEquals(ConfProblem.ENDPOINT_NO_PORT,
            problem(Fixtures.conf(key, peer = "Endpoint = nope") + "\n[Peer]\nEndpoint = a.surfshark.com:51820\n"))
    }

    @Test
    fun `a PrivateKey that is not a 32-byte base64 key is refused`() {
        for (bad in listOf("short", key.dropLast(1), key.dropLast(1) + "A", "!" + key.drop(1), key.dropLast(2) + "B=", key + "x")) {
            assertEquals(ConfProblem.BAD_PRIVATE_KEY, problem(Fixtures.conf(bad)), bad)
        }
    }

    @Test
    fun `Address is required and every Address and DNS entry must be an IP address`() {
        assertEquals(ConfProblem.NO_ADDRESS, problem("[Interface]\nPrivateKey = $key\n[Peer]\nEndpoint = a.surfshark.com:51820\n"))
        for (bad in listOf("10.14.0.256/16", "10.14.0.2/33", "10.14.0/16", "010.14.0.2", "fd00::2/129", "fd00:::2", "host.example", "10.14.0.2/16 # x")) {
            val text = "[Interface]\nPrivateKey = $key\nAddress = $bad\n[Peer]\nEndpoint = a.surfshark.com:51820\n"
            assertEquals(ConfProblem.BAD_ADDRESS, problem(text), bad)
        }
        for (bad in listOf("dns.example", "1.2.3.4/32", "1.2.3")) {
            val text = "[Interface]\nPrivateKey = $key\nAddress = 10.14.0.2\nDNS = $bad\n[Peer]\nEndpoint = a.surfshark.com:51820\n"
            assertEquals(ConfProblem.BAD_DNS, problem(text), bad)
        }
        val ok = imported("[Interface]\nPrivateKey = $key\nAddress = 10.14.0.2, ::ffff:10.0.0.1/128\nDNS = 2001:db8::53\n[Peer]\nEndpoint = a.surfshark.com:51820\n")
        assertEquals(listOf("10.14.0.2", "::ffff:10.0.0.1/128"), ok.addresses)
    }

    @Test
    fun `a file over 64 KiB is refused before it is read`() {
        val padded = Fixtures.conf(key) + "#".repeat(SurfsharkConf.MAX_BYTES)
        assertEquals(ConfProblem.TOO_LARGE, problem(padded))
        val atLimit = Fixtures.conf(key).let { it + "#".repeat(SurfsharkConf.MAX_BYTES - it.toByteArray().size) }
        imported(atLimit)
    }

    @Test
    fun `the key never shows in toString, and the stored form reads back`() {
        val k = imported(Fixtures.conf(key))
        assertFalse(k.toString().contains(key))
        assertFalse(SurfsharkConf.parse("garbage $key").toString().contains(key))
        assertEquals(k, SurfsharkKey.decode(k.encode()))
        assertEquals("[Interface]\nPrivateKey = $key\nAddress = 10.14.0.2/16\nDNS = 162.252.172.57, 149.154.159.92\n", k.encode())
        assertEquals(null, SurfsharkKey.decode("[Interface]\nAddress = 10.14.0.2/16\n"))
    }
}
