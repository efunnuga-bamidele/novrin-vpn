package org.novrin.vpn.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class LastProfileTest {
    private val home = Fixtures.profile("Home")
    private val office = Fixtures.profile("Office")

    @Test
    fun `the state round-trips, reconnect_last is on unless off, the last line wins`() {
        val s = LastProfileState(reconnectLast = false, profile = "Office")
        assertEquals(s, LastProfileState.decode(s.encode()))
        assertEquals(LastProfileState(), LastProfileState.decode(""))
        assertEquals(LastProfileState(true, "B"), LastProfileState.decode("last_profile=A\nlast_profile=B\n"))
        assertEquals("Home", LastProfileState().remember(home).profile)
    }

    @Test
    fun `the old last-location file keeps only reconnect_last`() {
        assertEquals(LastProfileState(false, null), LastProfileState.fromOldLastLocation("reconnect_last=off\nlast_location=Germany – Berlin\n"))
        assertEquals(LastProfileState(true, null), LastProfileState.fromOldLastLocation("last_location=Germany – Berlin\n"))
    }

    @Test
    fun `quick connect takes the last profile when reconnect_last is on, else the first, else none`() {
        val both = listOf(home, office)
        assertEquals(QuickConnect.Connect(office), LastProfile.quickConnect(LastProfileState(true, "Office"), both))
        assertEquals(QuickConnect.Connect(home), LastProfile.quickConnect(LastProfileState(false, "Office"), both))
        assertEquals(QuickConnect.Connect(home), LastProfile.quickConnect(LastProfileState(true, "Gone"), both))
        assertEquals(QuickConnect.Connect(home), LastProfile.quickConnect(LastProfileState(true, null), both))
        assertEquals(QuickConnect.Connect(office), LastProfile.quickConnect(LastProfileState(false, null), listOf(office)))
        assertEquals(QuickConnect.NoProfile, LastProfile.quickConnect(LastProfileState(true, "Home"), emptyList()))
        assertEquals(QuickConnect.Unreadable, LastProfile.quickConnect(LastProfileState(true, "Home"), null))
    }

    @Test
    fun `pick chooses by name alone the way quick connect does`() {
        val names = listOf("Home", "Office")
        assertEquals("Office", LastProfile.pick(LastProfileState(true, "Office"), names))
        assertEquals("Home", LastProfile.pick(LastProfileState(false, "Office"), names))
        assertEquals("Home", LastProfile.pick(LastProfileState(true, "Gone"), names))
        assertEquals("Home", LastProfile.pick(LastProfileState(true, null), names))
        assertEquals(null, LastProfile.pick(LastProfileState(true, "Home"), emptyList()))
    }
}
