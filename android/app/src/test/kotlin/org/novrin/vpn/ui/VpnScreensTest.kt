package org.novrin.vpn.ui

import androidx.compose.material3.SnackbarHostState
import com.github.takahirom.roborazzi.captureRoboImage
import java.net.UnknownHostException
import android.os.SystemClock
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import org.junit.Test
import org.junit.runner.RunWith
import org.novrin.vpn.core.Failure
import org.novrin.vpn.core.Location
import org.novrin.vpn.core.VpnStatus
import org.novrin.vpn.ui.look.NovrinTheme
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Renders the VPN screens in each state to PNG (build/outputs/roborazzi/vpn-android-<state>.png)
 * for comparison with the mockups. Motion is off so frames are deterministic.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w390dp-h844dp-xxhdpi")
class VpnScreensTest {
    private val key = "A".repeat(43) + "="
    private fun loc(country: String, city: String, code: String) =
        Location(country, city, code, "${code.lowercase()}-x.prod.surfshark.com", key, 10.0)
    private val list = listOf(
        loc("Germany", "Berlin", "DE"), loc("Germany", "Frankfurt", "DE"), loc("Netherlands", "Amsterdam", "NL"),
        loc("United Kingdom", "London", "UK"), loc("France", "Paris", "FR"), loc("Switzerland", "Zurich", "CH"),
        loc("Sweden", "Stockholm", "SE"), loc("Spain", "Madrid", "ES"), loc("United States", "New York", "US"),
    )
    private val berlin = "Germany – Berlin"
    private val base = VpnScreenState(
        status = VpnStatus.Down, connectedAt = null, chosen = null, lastLocation = berlin, reconnectLast = true,
        hasKey = true, nordInstalled = true, version = "1.0.0", list = ListState(list), query = "",
    )
    private val actions = VpnActions({}, {}, {}, {}, {}, {}, {}, {}, {}, {})

    private fun shot(name: String, state: VpnScreenState, sheet: Sheet = Sheet.None, fontScale: Float = 1f) =
        captureRoboImage("build/outputs/roborazzi/vpn-android-$name.png") {
            CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, fontScale)) {
                NovrinTheme(motion = false) { VpnScreen(state, actions, SnackbarHostState(), sheet) }
            }
        }

    @Test fun start() = shot("start", base)

    @Test fun connecting() = shot("connecting", base.copy(status = VpnStatus.Connecting(berlin)))

    @Test fun connected() = shot("connected", base.copy(status = VpnStatus.Connected(berlin), connectedAt = SystemClock.elapsedRealtime() - 3_000))

    @Test fun failedFont13() = shot("failed-font13", base.copy(status = VpnStatus.Failed(Failure.NO_NETWORK)), fontScale = 1.3f)

    @Test fun connectedLongNameFont13() {
        val long = loc("Bosnia and Herzegovina", "Sarajevo", "BA")
        shot(
            "connected-long-font13",
            base.copy(status = VpnStatus.Connected(long.name), connectedAt = SystemClock.elapsedRealtime() - 3_000, list = ListState(list + long)),
            fontScale = 1.3f,
        )
    }

    @Test fun locationSheet() = shot("location-sheet", base, Sheet.Location)

    @Test fun locationSheetError() =
        shot("location-sheet-error", base.copy(list = ListState(null, unavailable = true, error = UnknownHostException())), Sheet.Location)

    @Test fun settings() = shot("settings", base, Sheet.Settings)

    @Test
    @Config(qualifiers = "w1280dp-h800dp-xhdpi")
    fun tablet() = shot("tablet", base.copy(status = VpnStatus.Connected(berlin), connectedAt = SystemClock.elapsedRealtime() - 125_000))
}
