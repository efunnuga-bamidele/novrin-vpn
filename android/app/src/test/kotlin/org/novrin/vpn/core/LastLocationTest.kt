package org.novrin.vpn.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class LastLocationTest {
    private val all = ServerList.parse(Fixtures.serversJson())!!
    private val berlin = all.single { it.city == "Berlin" }

    @Test
    fun `reconnect-last is on when unset, and only off turns it off (desktop default)`() {
        assertEquals(LastLocationState(reconnectLast = true, location = null), LastLocationState())
        assertEquals(true, LastLocationState.decode("").reconnectLast)
        assertEquals(true, LastLocationState.decode("reconnect_last=maybe\n").reconnectLast)
        assertEquals(false, LastLocationState.decode("reconnect_last=off\n").reconnectLast)
        assertEquals(true, LastLocationState.decode("reconnect_last=off\nreconnect_last=on\n").reconnectLast)
    }

    @Test
    fun `the state reads back, the last line of a key winning`() {
        val s = LastLocationState(reconnectLast = false, location = "Germany – Berlin")
        assertEquals(s, LastLocationState.decode(s.encode()))
        assertEquals("Brazil – São Paulo", LastLocationState.decode("last_location=A – B\nlast_location=Brazil – São Paulo\n").location)
        assertEquals(null, LastLocationState.decode("last_location=\n").location)
        assertEquals("Germany – Berlin", LastLocationState().remember(berlin).location)
    }

    @Test
    fun `quick connect uses the last location only when reconnect-last is on, a key is saved and it is still listed`() {
        val on = LastLocationState(location = berlin.name)
        assertEquals(QuickConnect.Connect(berlin), LastLocation.quickConnect(on, hasKey = true, locations = all))
        assertEquals(QuickConnect.ReconnectLastOff, LastLocation.quickConnect(on.copy(reconnectLast = false), true, all))
        assertEquals(QuickConnect.NoLastLocation, LastLocation.quickConnect(LastLocationState(), true, all))
        assertEquals(QuickConnect.NoKey, LastLocation.quickConnect(on, hasKey = false, locations = all))
        assertEquals(QuickConnect.NotListed("Atlantis – Nowhere"),
            LastLocation.quickConnect(LastLocationState(location = "Atlantis – Nowhere"), true, all))
    }
}
