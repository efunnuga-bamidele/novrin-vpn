package org.novrin.vpn.ui

import android.provider.Settings
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.compose.LocalLifecycleOwner
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.novrin.vpn.core.VpnStatus
import org.novrin.vpn.ui.look.Looping
import org.novrin.vpn.ui.look.NovrinTheme
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Loops run only while connecting, with motion on, on a visible screen. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w390dp-h844dp-xxhdpi")
class MotionRulesTest {
    @get:Rule val rule = createComposeRule()

    private class Owner : LifecycleOwner {
        val registry = LifecycleRegistry.createUnsafe(this).apply { currentState = Lifecycle.State.RESUMED }
        override val lifecycle: Lifecycle get() = registry
    }

    private val owner = Owner()
    private val looping = SemanticsMatcher.expectValue(Looping, true)
    private val state = VpnScreenState(VpnStatus.Connecting("home"), null, emptyList(), null, null, true, "2.0.0")

    private fun show(motion: Boolean, status: VpnStatus = state.status) = rule.setContent {
        CompositionLocalProvider(LocalLifecycleOwner provides owner) {
            NovrinTheme(motion = motion) { VpnScreen(state.copy(status = status), VpnActions({}, {}, {}, {}, {}, {}, {}, {}), SnackbarHostState()) }
        }
    }

    @Test
    fun `connecting with motion on, the emblem, its ripples and the button glow loop`() {
        show(motion = true)
        rule.onAllNodes(looping).assertCountEquals(3)
    }

    @Test
    fun `with reduced motion nothing loops`() {
        show(motion = false)
        rule.onAllNodes(looping).assertCountEquals(0)
    }

    @Test
    fun `connected and idle, nothing loops`() {
        show(motion = true, status = VpnStatus.Connected("home"))
        rule.onAllNodes(looping).assertCountEquals(0)
    }

    @Test
    fun `in the background the loops stop`() {
        show(motion = true)
        rule.runOnIdle { owner.registry.currentState = Lifecycle.State.CREATED }
        rule.onAllNodes(looping).assertCountEquals(0)
        rule.runOnIdle { owner.registry.currentState = Lifecycle.State.RESUMED }
        rule.onAllNodes(looping).assertCountEquals(3)
    }

    @Test
    fun `animations turned off in Settings are seen on the next resume`() {
        val resolver = RuntimeEnvironment.getApplication().contentResolver
        Settings.Global.putFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f)
        rule.setContent {
            CompositionLocalProvider(LocalLifecycleOwner provides owner) {
                NovrinTheme { VpnScreen(state, VpnActions({}, {}, {}, {}, {}, {}, {}, {}), SnackbarHostState()) }
            }
        }
        rule.onAllNodes(looping).assertCountEquals(3)
        rule.runOnIdle {
            owner.registry.currentState = Lifecycle.State.STARTED
            Settings.Global.putFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, 0f)
            owner.registry.currentState = Lifecycle.State.RESUMED
        }
        rule.onAllNodes(looping).assertCountEquals(0)
    }
}
