package org.novrin.vpn.ui

import android.os.SystemClock
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isSelectable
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
import org.novrin.vpn.core.ConfResult
import org.novrin.vpn.core.Fixtures
import org.novrin.vpn.core.Profile
import org.novrin.vpn.core.VpnStatus
import org.novrin.vpn.core.WgConf
import org.novrin.vpn.ui.look.NovrinTheme
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.shadows.ShadowSystemClock

/**
 * What the VPN screen does, not how it looks: the profile it shows, Connect and Disconnect, the
 * reconnect switch, the Profiles sheet (pick, import, scan, remove), TalkBack, touch targets, the clock.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w390dp-h844dp-xxhdpi")
class VpnScreenBehaviourTest {
    @get:Rule val rule = createComposeRule()

    private fun profile(name: String, host: String): Profile = (
        WgConf.parse(name, Fixtures.conf(peer = "PublicKey = ${Fixtures.newKey()}\nAllowedIPs = 0.0.0.0/0\nEndpoint = $host:51820"))
            as ConfResult.Imported
        ).profile
    private val home = profile("home", "myhome.duckdns.org")
    private val cabin = profile("cabin", "cabin.example.net")
    private val empty = VpnScreenState(
        status = VpnStatus.Down, connectedAt = null, profiles = emptyList(), chosen = null, lastProfile = null,
        reconnectLast = true, version = "2.0.0",
    )
    private val base = empty.copy(profiles = listOf(home, cabin).map { it.summary() }, lastProfile = "home")

    private val calls = mutableListOf<String>()
    private val toggled = mutableListOf<Boolean>()
    private val actions = VpnActions(
        connect = { calls += "connect" },
        disconnect = { calls += "disconnect" },
        pick = { calls += "pick ${it.name}" },
        setReconnectLast = { toggled += it },
        importFile = { calls += "importFile" },
        scanQr = { calls += "scanQr" },
        remove = { calls += "remove $it" },
        openVpnSettings = { calls += "openVpnSettings" },
    )

    private fun show(state: VpnScreenState, sheet: Sheet = Sheet.None) =
        rule.setContent { NovrinTheme(motion = false) { VpnScreen(state, actions, SnackbarHostState(), sheet) } }

    @Test
    fun `with no profile stored, Home says how to add one`() {
        show(empty)
        rule.onNodeWithText("Not connected").assertExists()
        rule.onNodeWithText("None yet").assertExists()
        rule.onNodeWithText("Add one from your Novrin Server").assertExists()
        rule.onNodeWithText("Add your home server", substring = true).assertExists()
    }

    @Test
    fun `down, Home shows the quick-connect profile and its server, and Connect connects`() {
        show(base.copy(reconnectLast = true, lastProfile = "cabin"))
        rule.onNodeWithText("cabin · cabin.example.net").assertExists()
        rule.onNodeWithText("Connect").performClick()
        assertEquals(listOf("connect"), calls)
    }

    @Test
    fun `the profile shown is the one in use while up or on its way, the picked one while down`() {
        var state by mutableStateOf(base.copy(status = VpnStatus.Connected("cabin"), chosen = "home"))
        rule.setContent { NovrinTheme(motion = false) { VpnScreen(state, actions, SnackbarHostState()) } }
        rule.onNodeWithText("Connected · cabin").assertExists()
        rule.onNodeWithText("Server cabin.example.net").assertExists()
        rule.onAllNodesWithText("myhome.duckdns.org").assertCountEquals(0)
        state = state.copy(status = VpnStatus.Connecting("cabin"))
        rule.onNodeWithText("Connecting…").assertExists()
        rule.onNodeWithText("cabin · cabin.example.net").assertExists()
        state = state.copy(status = VpnStatus.Down)
        rule.onNodeWithText("home · myhome.duckdns.org").assertExists()
        rule.onAllNodesWithText("cabin.example.net").assertCountEquals(0)
    }

    @Test
    fun `up, the button disconnects, and on its way it cancels`() {
        var state by mutableStateOf(base.copy(status = VpnStatus.Connected("home"), connectedAt = SystemClock.elapsedRealtime()))
        rule.setContent { NovrinTheme(motion = false) { VpnScreen(state, actions, SnackbarHostState()) } }
        rule.onNodeWithText("Disconnect").performClick()
        state = state.copy(status = VpnStatus.Connecting("home"), connectedAt = null)
        rule.onNodeWithText("Cancel").performClick()
        assertEquals(listOf("disconnect", "disconnect"), calls)
    }

    @Test
    fun `TalkBack hears the state line change`() {
        show(base)
        val title = rule.onNodeWithText("Not connected").fetchSemanticsNode()
        assertEquals(LiveRegionMode.Polite, title.config[SemanticsProperties.LiveRegion])
    }

    @Test
    fun `the whole reconnect tile is the switch, read with its label`() {
        show(base)
        val row = rule.onNode(isToggleable() and hasText("Reconnect to my last profile", substring = true))
        row.assertIsOn()
        row.performClick()
        assertEquals(listOf(false), toggled)
        rule.onAllNodes(isToggleable()).assertCountEquals(1)
    }

    @Test
    fun `the Profiles sheet lists the profiles as radio buttons, the shown one selected, and a pick picks`() {
        show(base.copy(chosen = "cabin"), Sheet.Profiles)
        val radio = SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.RadioButton)
        rule.onAllNodes(isSelectable() and radio).assertCountEquals(2)
        rule.onNode(isSelectable() and hasText("cabin", substring = true)).assertIsSelected()
        rule.onNode(isSelectable() and hasText("home", substring = true)).assertIsNotSelected().performClick()
        assertEquals(listOf("pick home"), calls)
    }

    @Test
    fun `stored profiles that cannot be opened now are said so, not shown as none`() {
        show(empty.copy(profilesUnreadable = true), Sheet.Profiles)
        rule.onNodeWithText("Your saved profiles can't be opened right now", substring = true).assertExists()
        rule.onNodeWithText("Add your home server", substring = true).assertDoesNotExist()
    }

    @Test
    fun `the Profiles sheet imports a file and scans a QR code`() {
        show(empty, Sheet.Profiles)
        rule.onNodeWithText("Add your home server", substring = true).assertExists()
        rule.onNodeWithText("Import file").performClick()
        rule.onNodeWithText("Scan QR code").performClick()
        assertEquals(listOf("importFile", "scanQr"), calls)
    }

    @Test
    fun `remove asks first and removes only on confirm`() {
        show(base, Sheet.Profiles)
        rule.onNodeWithContentDescription("Remove cabin").performClick()
        rule.onNodeWithText("Remove cabin?").assertExists()
        rule.onNodeWithText("Cancel").performClick()
        rule.onAllNodesWithText("Remove cabin?").assertCountEquals(0)
        assertEquals(emptyList<String>(), calls)
        rule.onNodeWithContentDescription("Remove cabin").performClick()
        rule.onNodeWithText("Remove").performClick()
        assertEquals(listOf("remove cabin"), calls)
    }

    @Test
    fun `buttons, radio buttons and switches are at least 48 dp`() {
        val targets = listOf(Role.Button, Role.Switch, Role.RadioButton)
            .map { SemanticsMatcher.expectValue(SemanticsProperties.Role, it) }.reduce { a, b -> a or b }
        show(base, Sheet.Profiles)
        val nodes = rule.onAllNodes(targets).fetchSemanticsNodes()
        val small = nodes.filter { n ->
            with(rule.density) { n.boundsInRoot.width < 48.dp.toPx() - 1 || n.boundsInRoot.height < 48.dp.toPx() - 1 }
        }
        assertTrue(nodes.size >= 6)
        assertEquals(emptyList<String>(), small.map { it.config.toString() })
    }

    @Test
    fun `an open sheet hides what is behind it from TalkBack`() {
        show(base, Sheet.Profiles)
        rule.onAllNodesWithText("Not connected").assertCountEquals(0)
        rule.onNodeWithContentDescription("Close").performClick()
        rule.onNodeWithText("Not connected").assertExists()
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
        val state = base.copy(status = VpnStatus.Connected("home"), connectedAt = SystemClock.elapsedRealtime())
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
