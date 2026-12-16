package org.novrin.vpn.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test

class ServerAddressTest {
    @Test
    fun `IPv4 is used when the name has one, even listed after IPv6`() {
        assertEquals("203.0.113.7", ServerAddress.pick(listOf("2001:db8::7", "203.0.113.7")))
        assertEquals("203.0.113.7", ServerAddress.pick(listOf("203.0.113.7", "2001:db8::7")))
    }

    @Test
    fun `IPv6 is the fallback when the name has no IPv4, none for no address`() {
        assertEquals("2001:db8::7", ServerAddress.pick(listOf("2001:db8::7", "2001:db8::8")))
        assertNull(ServerAddress.pick(emptyList()))
    }
}
