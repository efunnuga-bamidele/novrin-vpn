package org.novrin.vpn.ui.look

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Renders every ui/look component in each state to PNG (build/outputs/roborazzi/vpn-android-kit-*.png)
 * for comparison with the mockups. Motion is off so frames are deterministic (the reduced-motion path).
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], qualifiers = "w390dp-h844dp-xxhdpi")
class LookGalleryTest {
    private fun shot(name: String, content: @Composable () -> Unit) =
        captureRoboImage("build/outputs/roborazzi/vpn-android-kit-$name.png") {
            NovrinTheme(motion = false) { content() }
        }

    @Test
    fun surfaces() = shot("surfaces") {
        Backdrop(Modifier.size(390.dp, 844.dp)) {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Novrin VPN", style = NovrinType.AppBar)
                for (state in HeroState.entries) {
                    Box(
                        Modifier.fillMaxWidth().height(96.dp).clip(RoundedCornerShape(NovrinRadii.Hero))
                            .drawBehind { NovrinBrushes.hero(state).forEach { drawRect(it) } },
                        contentAlignment = Alignment.Center,
                    ) { Text(state.name, style = NovrinType.HeroTitle) }
                }
                GlassCard(Modifier.fillMaxWidth(), onClick = {}) {
                    Column {
                        Text("Location", style = NovrinType.TileLabel)
                        Text("Germany, Berlin", style = NovrinType.TileValue)
                        Text("Server picked automatically", style = NovrinType.Caption)
                    }
                }
                GlassCard(Modifier.fillMaxWidth()) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text("Reconnect to my last country", style = NovrinType.TileLabel)
                            Text("Last: Germany", style = NovrinType.Caption)
                        }
                        NovrinSwitch(true, {})
                    }
                }
                GlassCard(Modifier.fillMaxWidth()) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text("Kill switch", style = NovrinType.TileLabel)
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                StatusDot(Status.Attention)
                                Spacer(Modifier.width(6.dp))
                                Text("Off in Android", style = NovrinType.Caption)
                            }
                        }
                        NovrinSwitch(false, {})
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    for (s in Status.entries) StatusDot(s)
                    StatusDot(Status.Ok, size = 12.dp)
                }
                Text("OVERLINE", style = NovrinType.Overline)
                Text("Body text, 14 on 20.", style = NovrinType.Body)
            }
        }
    }

    @Test
    fun buttons() = shot("buttons") {
        Backdrop {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row {
                    RoundActionButton("Connect", ActionMode.Idle, {})
                    RoundActionButton("Cancel", ActionMode.Running, {}, progress = .5f)
                }
                Row {
                    RoundActionButton("Disconnect", ActionMode.Connected, {}, progress = 1f)
                    RoundActionButton("Check again", ActionMode.Done, {})
                }
            }
        }
    }

    @Test
    fun emblems() = shot("emblems") {
        Backdrop {
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    for (state in HeroState.entries) GlobeEmblem(state, size = 112.dp)
                }
                GlobeEmblem(HeroState.Connected)
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    for (e in MiniEmblem.entries) Emblem(e)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    for (e in MiniEmblem.entries) Emblem(e, size = 64.dp)
                }
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    for (e in MiniEmblem.entries) Emblem(e, size = 28.dp, saturation = .45f)
                }
            }
        }
    }
}
