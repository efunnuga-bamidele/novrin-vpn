package org.novrin.vpn.ui

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test
import org.novrin.vpn.core.Location
import org.novrin.vpn.core.VpnStatus

class PlacesTest {
    private val key = "A".repeat(43) + "="
    private val berlin = Location("Germany", "Berlin", "DE", "de-ber.prod.surfshark.com", key, 10.0)
    private val london = Location("United Kingdom", "London", "UK", "uk-lon.prod.surfshark.com", key, 10.0)

    @Test
    fun `a listed name gives its country code, an unlisted one only its words`() {
        assertEquals(Place("Germany", "Berlin", "DE"), placeOf("Germany – Berlin", listOf(berlin)))
        assertEquals(Place("France", "Paris", ""), placeOf("France – Paris", listOf(berlin)))
        assertEquals("Germany, Berlin", placeOf("Germany – Berlin", null).label)
    }

    @Test
    fun `flags come from regional indicators, Surfshark's UK is GB`() {
        assertEquals("🇩🇪", flagEmoji("DE"))
        assertEquals(flagEmoji("GB"), flagEmoji("UK"))
        assertEquals("", flagEmoji(""))
        assertEquals("", flagEmoji("D1"))
    }

    @Test
    fun `the connection clock is minutes and seconds, hours from an hour`() {
        assertEquals("00:03", clock(3))
        assertEquals("59:59", clock(3599))
        assertEquals("1:00:05", clock(3605))
    }

    @Test
    fun `the connected time survives repeats of the same status and restarts on a new connect`() {
        val berlinUp = VpnStatus.Connected(berlin.name)
        assertEquals(100L, connectedAtAfter(VpnStatus.Connecting(berlin.name), berlinUp, null, 100))
        assertEquals(100L, connectedAtAfter(berlinUp, berlinUp, 100, 200))
        assertEquals(300L, connectedAtAfter(berlinUp, VpnStatus.Connected(london.name), 100, 300))
        assertNull(connectedAtAfter(berlinUp, VpnStatus.Down, 100, 400))
    }

    @Test
    fun `Connect uses the chosen location, else the last, only when listed`() {
        val list = listOf(berlin, london)
        assertEquals(london, connectTarget(london.name, berlin.name, list))
        assertEquals(berlin, connectTarget(null, berlin.name, list))
        assertNull(connectTarget(null, "Spain – Madrid", list))
        assertNull(connectTarget(null, null, list))
        assertNull(connectTarget(berlin.name, null, null))
    }

    @Test
    fun `a pick switches the tunnel only to another location while it is up or on its way`() {
        assertEquals(false, pickSwitches(VpnStatus.Connected(berlin.name), berlin))
        assertEquals(false, pickSwitches(VpnStatus.Connecting(berlin.name), berlin))
        assertEquals(true, pickSwitches(VpnStatus.Connected(berlin.name), london))
        assertEquals(true, pickSwitches(VpnStatus.Connecting(berlin.name), london))
        assertEquals(false, pickSwitches(VpnStatus.Down, london))
    }
}
