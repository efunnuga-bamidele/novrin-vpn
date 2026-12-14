package org.novrin.vpn.ui

import android.os.SystemClock
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.compose.LocalLifecycleOwner
import java.time.Duration
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.novrin.vpn.core.Location
import org.novrin.vpn.core.VpnStatus
import org.novrin.vpn.ui.look.NovrinTheme
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowSystemClock

/** What the VPN screen does, not how it looks: tile location, the reconnect switch, sheets, touch targets, the clock. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w390dp-h844dp-xxhdpi")
class VpnScreenBehaviourTest {
    @get:Rule val rule = createComposeRule()

    private val key = "A".repeat(43) + "="
    private fun loc(country: String, city: String, code: String) =
        Location(country, city, code, "${code.lowercase()}-x.prod.surfshark.com", key, 10.0)
    private val list = listOf(loc("Germany", "Berlin", "DE"), loc("France", "Paris", "FR"))
    private val berlin = "Germany – Berlin"
    private val paris = "France – Paris"
    private val base = VpnScreenState(
        status = VpnStatus.Down, connectedAt = null, chosen = null, lastLocation = berlin, reconnectLast = true,
        hasKey = true, nordInstalled = false, version = "1.0.0", list = ListState(list), query = "",
    )
    private val toggled = mutableListOf<Boolean>()
    private var refreshes = 0
    private val actions = VpnActions({}, {}, {}, {}, { refreshes++ }, { toggled += it }, {}, {}, {}, {})

    private fun show(state: VpnScreenState, sheet: Sheet = Sheet.None) =
        rule.setContent { NovrinTheme(motion = false) { VpnScreen(state, actions, SnackbarHostState(), sheet) } }

    @Test
    fun `the location tile shows the location in use while up or on its way, the picked one while down`() {
        var state by mutableStateOf(base.copy(status = VpnStatus.Connected(paris), chosen = berlin))
        rule.setContent { NovrinTheme(motion = false) { VpnScreen(state, actions, SnackbarHostState()) } }
        rule.onNodeWithText("France, Paris").assertExists()
        rule.onAllNodesWithText("Germany, Berlin").assertCountEquals(0)
        state = state.copy(status = VpnStatus.Connecting(paris))
        rule.onNodeWithText("France, Paris").assertExists()
        state = state.copy(status = VpnStatus.Down)
        rule.onNodeWithText("Germany, Berlin").assertExists()
        rule.onAllNodesWithText("France, Paris").assertCountEquals(0)
    }

    @Test
    fun `the whole reconnect tile is the switch, read with its label`() {
        show(base)
        val row = rule.onNode(isToggleable() and hasText("Reconnect to my last country", substring = true))
        row.assertIsOn()
        row.performClick()
        assertEquals(listOf(false), toggled)
        rule.onAllNodes(isToggleable()).assertCountEquals(1)
    }

    @Test
    fun `buttons and switches are at least 48 dp`() {
        val buttons = SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Button) or
            SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Switch)
        show(base.copy(list = ListState(null, unavailable = true), query = "x"), Sheet.Location)
        val small = rule.onAllNodes(buttons).fetchSemanticsNodes().filter { n ->
            with(rule.density) { n.boundsInRoot.width < 48.dp.toPx() - 1 || n.boundsInRoot.height < 48.dp.toPx() - 1 }
        }
        assertTrue(rule.onAllNodes(buttons).fetchSemanticsNodes().size >= 4)
        assertEquals(emptyList<String>(), small.map { it.config.toString() })
    }

    @Test
    fun `an open sheet hides what is behind it from TalkBack, the list sheet refreshes the list`() {
        show(base, Sheet.Location)
        rule.onAllNodesWithText("Not connected").assertCountEquals(0)
        rule.onNodeWithContentDescription("Close").assertExists()
        rule.onNodeWithContentDescription("Refresh the list").performClick()
        assertEquals(1, refreshes)
    }

    private class Owner : LifecycleOwner {
        val registry = LifecycleRegistry.createUnsafe(this).apply { currentState = Lifecycle.State.RESUMED }
        override val lifecycle: Lifecycle get() = registry
    }

    /** Moves Android's clock (what the screen reads) and then the test's frame clock (what its delays wait on). */
    private fun advance(ms: Long) {
        ShadowSystemClock.advanceBy(Duration.ofMillis(ms))
        rule.mainClock.advanceTimeBy(ms)
        rule.waitForIdle()
    }

    private fun shownClock(): String =
        rule.onNode(hasText("connected for", substring = true)).fetchSemanticsNode().config[SemanticsProperties.Text].joinToString()

    @Test
    fun `the connected time ticks in the foreground and stops in the background`() {
        val owner = Owner()
        rule.mainClock.autoAdvance = false
        val state = base.copy(status = VpnStatus.Connected(berlin), connectedAt = SystemClock.elapsedRealtime())
        rule.setContent {
            CompositionLocalProvider(LocalLifecycleOwner provides owner) {
                NovrinTheme(motion = false) { VpnScreen(state, actions, SnackbarHostState()) }
            }
        }
        rule.waitForIdle()
        advance(3_000)
        val ticking = shownClock()
        assertTrue(ticking, ticking.endsWith("00:03"))
        rule.runOnIdle { owner.registry.currentState = Lifecycle.State.CREATED }
        advance(5_000)
        assertEquals(ticking, shownClock())
        rule.runOnIdle { owner.registry.currentState = Lifecycle.State.RESUMED }
        advance(16)
        assertTrue(shownClock(), shownClock().endsWith("00:08"))
    }
}
