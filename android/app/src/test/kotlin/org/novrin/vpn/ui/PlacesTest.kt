package org.novrin.vpn.ui

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test
import org.novrin.vpn.core.VpnStatus

class PlacesTest {
    @Test
    fun `the connection clock is minutes and seconds, hours from an hour`() {
        assertEquals("00:03", clock(3))
        assertEquals("59:59", clock(3599))
        assertEquals("1:00:05", clock(3605))
    }

    @Test
    fun `the connected time survives repeats of the same status and restarts on a new connect`() {
        val homeUp = VpnStatus.Connected("home")
        assertEquals(100L, connectedAtAfter(VpnStatus.Connecting("home"), homeUp, null, 100))
        assertEquals(100L, connectedAtAfter(homeUp, homeUp, 100, 200))
        assertEquals(300L, connectedAtAfter(homeUp, VpnStatus.Connected("cabin"), 100, 300))
        assertNull(connectedAtAfter(homeUp, VpnStatus.Down, 100, 400))
    }
}
