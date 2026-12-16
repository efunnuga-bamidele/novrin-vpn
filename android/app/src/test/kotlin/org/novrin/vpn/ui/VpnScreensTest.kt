package org.novrin.vpn.ui

import android.os.SystemClock
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import com.github.takahirom.roborazzi.captureRoboImage
import org.junit.Test
import org.junit.runner.RunWith
import org.novrin.vpn.core.ConfResult
import org.novrin.vpn.core.Failure
import org.novrin.vpn.core.Fixtures
import org.novrin.vpn.core.Profile
import org.novrin.vpn.core.VpnStatus
import org.novrin.vpn.core.WgConf
import org.novrin.vpn.ui.look.NovrinStyle
import org.novrin.vpn.ui.look.NovrinTheme
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Renders the VPN screens in each state to PNG (build/outputs/roborazzi/vpn2-android-<state>.png)
 * for comparison with the mockups. Motion is off so frames are deterministic.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w390dp-h844dp-xxhdpi")
class VpnScreensTest {
    private fun profile(name: String, host: String): Profile = (
        WgConf.parse(name, Fixtures.conf(peer = "PublicKey = ${Fixtures.newKey()}\nAllowedIPs = 0.0.0.0/0\nEndpoint = $host:51820"))
            as ConfResult.Imported
        ).profile
    private val home = profile("home", "myhome.duckdns.org")
    private val profiles = listOf(home, profile("cabin", "cabin.example.net"), profile("parents", "203.0.113.7"))
    private val empty = VpnScreenState(
        status = VpnStatus.Down, connectedAt = null, profiles = emptyList(), chosen = null, lastProfile = null,
        reconnectLast = true, version = "2.0.0",
    )
    private val base = empty.copy(profiles = profiles.map { it.summary() }, lastProfile = "home")
    private val actions = VpnActions({}, {}, {}, {}, {}, {}, {}, {})

    private fun shot(name: String, state: VpnScreenState, sheet: Sheet = Sheet.None, fontScale: Float = 1f, style: NovrinStyle = NovrinStyle.Novrin) =
        captureRoboImage("build/outputs/roborazzi/vpn2-android-$name.png") {
            CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, fontScale)) {
                NovrinTheme(style, motion = false) { VpnScreen(state, actions, SnackbarHostState(), sheet) }
            }
        }

    private fun up(state: VpnScreenState, name: String, secondsAgo: Long = 3) =
        state.copy(status = VpnStatus.Connected(name), connectedAt = SystemClock.elapsedRealtime() - secondsAgo * 1000)

    @Test fun homeEmpty() = shot("home-empty", empty)

    @Test fun homeDisconnected() = shot("home-disconnected", base)

    @Test fun connecting() = shot("connecting", base.copy(status = VpnStatus.Connecting("home")))

    @Test fun connected() = shot("home-connected", up(base, "home"))

    @Test fun connectedViolet() = shot("home-connected-violet", up(base, "home"), style = NovrinStyle.Violet)

    @Test fun connectedEmerald() = shot("home-connected-emerald", up(base, "home"), style = NovrinStyle.Emerald)

    @Test fun connectedEmber() = shot("home-connected-ember", up(base, "home"), style = NovrinStyle.Ember)

    @Test fun failedFont13() = shot("failed-font13", base.copy(status = VpnStatus.Failed(Failure.NO_NETWORK)), fontScale = 1.3f)

    @Test fun connectedLongNameFont13() {
        val long = profile("my-parents-house-in-the-countryside", "a-rather-long-dynamic-name.duckdns.org")
        shot("connected-long-font13", up(base.copy(profiles = base.profiles + long.summary()), long.name), fontScale = 1.3f)
    }

    @Test fun profilesSheet() = shot("profiles-sheet", up(base, "cabin"), Sheet.Profiles)

    @Test fun profilesSheetEmpty() = shot("profiles-sheet-empty", empty, Sheet.Profiles)

    @Test fun settings() = shot("settings", base, Sheet.Settings)

    @Test fun killSwitch() = shot("killswitch", base, Sheet.KillSwitch)

    @Test
    @Config(qualifiers = "w1280dp-h800dp-xhdpi")
    fun tablet() = shot("tablet", up(base, "home", secondsAgo = 125))
}
