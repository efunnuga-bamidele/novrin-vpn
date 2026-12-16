package org.novrin.vpn.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class WatchdogTest {
    private val t0 = 1_700_000_000_000L
    private val min = 60_000L

    @Test
    fun `a handshake within three minutes needs nothing`() {
        assertFalse(Watchdog.shouldResolve(t0 + 2 * min, handshakeMs = t0, resolvedMs = t0 - 10 * min))
        assertFalse(Watchdog.shouldResolve(t0 + 2 * min, handshakeMs = t0 + min, resolvedMs = t0))
    }

    @Test
    fun `no handshake for three minutes looks the name up again`() {
        assertTrue(Watchdog.shouldResolve(t0 + 3 * min, handshakeMs = t0, resolvedMs = t0 - 10 * min))
        // Never a handshake: counted from the connect's own lookup.
        assertFalse(Watchdog.shouldResolve(t0 + 2 * min, handshakeMs = 0L, resolvedMs = t0))
        assertTrue(Watchdog.shouldResolve(t0 + 4 * min, handshakeMs = 0L, resolvedMs = t0))
    }

    @Test
    fun `a server that stays silent is looked up at most every three minutes`() {
        assertFalse(Watchdog.shouldResolve(t0 + 10 * min, handshakeMs = t0, resolvedMs = t0 + 8 * min))
        assertTrue(Watchdog.shouldResolve(t0 + 11 * min, handshakeMs = t0, resolvedMs = t0 + 8 * min))
    }

    @Test
    fun `only a new address is put in`() {
        assertTrue(Watchdog.shouldReapply("203.0.113.7", "198.51.100.9"))
        assertFalse(Watchdog.shouldReapply("203.0.113.7", "203.0.113.7"))
        assertFalse(Watchdog.shouldReapply("203.0.113.7", null))
    }

    @Test
    fun `connected only once the server has answered`() {
        assertEquals(VpnStatus.Connecting("Home"), Watchdog.status("Home", 0L))
        assertEquals(VpnStatus.Connected("Home"), Watchdog.status("Home", t0))
    }

    @Test
    fun `checks often only while waiting for the first handshake, briefly`() {
        assertEquals(Watchdog.FIRST_CHECK_MS, Watchdog.nextCheckMs(sinceUpMs = 5_000L, handshakeMs = 0L))
        assertEquals(Watchdog.CHECK_MS, Watchdog.nextCheckMs(sinceUpMs = 5_000L, handshakeMs = t0))
        assertEquals(Watchdog.CHECK_MS, Watchdog.nextCheckMs(sinceUpMs = Watchdog.FIRST_WINDOW_MS, handshakeMs = 0L))
    }
}
