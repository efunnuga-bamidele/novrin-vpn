package org.novrin.vpn.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.novrin.vpn.R
import org.novrin.vpn.vpn.Notices

class ControlTest {
    private val home = Fixtures.profile("Home")

    @Test
    fun `the app's actions map to their commands, anything else is the system's always-on start`() {
        assertEquals(ServiceCommand.Connect("Home"), ServiceControl.command(ServiceControl.ACTION_CONNECT, "Home"))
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
            assertEquals(null, ServiceControl.openAppNotice(ServiceCommand.Connect("Home"), f), "app, $f")
        }
    }

    @Test
    fun `the always-on start waits up to a minute for a network, the others a few seconds`() {
        assertEquals(60L, ServiceControl.networkWaitSeconds(ServiceCommand.AlwaysOn))
        assertEquals(5L, ServiceControl.networkWaitSeconds(ServiceCommand.Quick))
        assertEquals(5L, ServiceControl.networkWaitSeconds(ServiceCommand.Connect("Home")))
    }

    @Test
    fun `quick connect either names a profile or a reason to stay down`() {
        assertEquals(home to null, ServiceControl.target(QuickConnect.Connect(home)))
        assertEquals(null to Failure.NO_PROFILE, ServiceControl.target(QuickConnect.NoProfile))
        assertEquals(null to Failure.PROFILES_LOCKED, ServiceControl.target(QuickConnect.Unreadable))
    }

    @Test
    fun `profiles that cannot be opened are locked, not none, for an explicit connect and for quick connect`() {
        assertEquals(null to Failure.PROFILES_LOCKED, ServiceControl.target("Home", null))
        assertEquals(null to Failure.PROFILES_LOCKED, ServiceControl.target(LastProfile.quickConnect(LastProfileState(), null)))
        assertEquals(null to Failure.NO_PROFILE, ServiceControl.target(LastProfile.quickConnect(LastProfileState(), emptyList())))
        assertEquals(TileAction.OPEN_APP, TileDecision.onTap(VpnStatus.Down, true) { LastProfile.quickConnect(LastProfileState(), null) })
        assertEquals(R.string.failure_profiles_locked, Notices.failureText(Failure.PROFILES_LOCKED))
    }

    @Test
    fun `an explicit connect finds its profile, or says none is stored or it is gone`() {
        assertEquals(home to null, ServiceControl.target("Home", listOf(home)))
        assertEquals(null to Failure.PROFILE_GONE, ServiceControl.target("Office", listOf(home)))
        assertEquals(null to Failure.NO_PROFILE, ServiceControl.target("Home", emptyList()))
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
        assertEquals(TileAction.CONNECT, TileDecision.onTap(VpnStatus.Down, true) { QuickConnect.Connect(home) })
        assertEquals(TileAction.CONNECT, TileDecision.onTap(VpnStatus.Failed(Failure.TUNNEL), true) { QuickConnect.Connect(home) })
        assertEquals(TileAction.OPEN_APP, TileDecision.onTap(VpnStatus.Down, true) { QuickConnect.NoProfile })
    }
}
