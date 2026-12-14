package org.novrin.vpn.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class ControlTest {
    private val berlin = Location("Germany", "Berlin", "DE", "de-ber.prod.surfshark.com", "${"B".repeat(43)}=", 1.0)

    @Test
    fun `the app's actions map to their commands, anything else is the system's always-on start`() {
        assertEquals(ServiceCommand.Connect("Germany – Berlin"), ServiceControl.command(ServiceControl.ACTION_CONNECT, "Germany – Berlin"))
        assertEquals(ServiceCommand.Quick, ServiceControl.command(ServiceControl.ACTION_CONNECT, null))
        assertEquals(ServiceCommand.Quick, ServiceControl.command(ServiceControl.ACTION_QUICK, null))
        assertEquals(ServiceCommand.Disconnect, ServiceControl.command(ServiceControl.ACTION_DISCONNECT, "x"))
        assertEquals(ServiceCommand.AlwaysOn, ServiceControl.command(null, null))
        assertEquals(ServiceCommand.AlwaysOn, ServiceControl.command("android.net.VpnService", null))
    }

    @Test
    fun `the service's own start during a switch does nothing, never an always-on connect`() {
        assertEquals(ServiceCommand.Stay, ServiceControl.command(ServiceControl.ACTION_STAY, null))
    }

    @Test
    fun `every failure of a start not made in the app posts the open-the-app notice, the app's own never`() {
        for (f in Failure.entries) {
            assertEquals(f, ServiceControl.openAppNotice(ServiceCommand.AlwaysOn, f), "always-on, $f")
            assertEquals(f, ServiceControl.openAppNotice(ServiceCommand.Quick, f), "tile, $f")
            assertEquals(null, ServiceControl.openAppNotice(ServiceCommand.Connect("Germany – Berlin"), f), "app, $f")
        }
    }

    @Test
    fun `the always-on start waits up to a minute for a network, the others a few seconds`() {
        assertEquals(60L, ServiceControl.networkWaitSeconds(ServiceCommand.AlwaysOn))
        assertEquals(5L, ServiceControl.networkWaitSeconds(ServiceCommand.Quick))
        assertEquals(5L, ServiceControl.networkWaitSeconds(ServiceCommand.Connect("Germany – Berlin")))
    }

    @Test
    fun `quick connect either names a location or a reason to stay down`() {
        assertEquals(berlin to null, ServiceControl.target(QuickConnect.Connect(berlin)))
        assertEquals(null to Failure.RECONNECT_OFF, ServiceControl.target(QuickConnect.ReconnectLastOff))
        assertEquals(null to Failure.NO_LAST_LOCATION, ServiceControl.target(QuickConnect.NoLastLocation))
        assertEquals(null to Failure.NO_KEY, ServiceControl.target(QuickConnect.NoKey))
        assertEquals(null to Failure.NOT_LISTED, ServiceControl.target(QuickConnect.NotListed("Mars – Base")))
    }

    @Test
    fun `connecting and connected count as on, down and failed as off`() {
        assertTrue(VpnStatus.Connecting("a").active)
        assertTrue(VpnStatus.Connected("a").active)
        assertFalse(VpnStatus.Down.active)
        assertFalse(VpnStatus.Failed(Failure.TUNNEL).active)
    }

    @Test
    fun `tile taps`() {
        val never = { error("not asked") }
        assertEquals(TileAction.DISCONNECT, TileDecision.onTap(VpnStatus.Connected("a"), true, never))
        assertEquals(TileAction.DISCONNECT, TileDecision.onTap(VpnStatus.Connecting("a"), false, never))
        assertEquals(TileAction.OPEN_APP, TileDecision.onTap(VpnStatus.Down, false, never))
        assertEquals(TileAction.CONNECT, TileDecision.onTap(VpnStatus.Down, true) { QuickConnect.Connect(berlin) })
        assertEquals(TileAction.CONNECT, TileDecision.onTap(VpnStatus.Failed(Failure.TUNNEL), true) { QuickConnect.Connect(berlin) })
        for (q in listOf(QuickConnect.ReconnectLastOff, QuickConnect.NoLastLocation, QuickConnect.NoKey, QuickConnect.NotListed("x"))) {
            assertEquals(TileAction.OPEN_APP, TileDecision.onTap(VpnStatus.Down, true) { q })
        }
    }
}
