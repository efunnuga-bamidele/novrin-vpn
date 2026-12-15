package org.novrin.vpn.ui

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.requiredSizeIn
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Snackbar
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import android.os.SystemClock
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import java.io.IOException
import kotlinx.coroutines.delay
import org.novrin.vpn.R
import org.novrin.vpn.core.Location
import org.novrin.vpn.core.ServerList
import org.novrin.vpn.core.VpnStatus
import org.novrin.vpn.ui.look.ActionMode
import org.novrin.vpn.ui.look.GlassCard
import org.novrin.vpn.ui.look.GlobeEmblem
import org.novrin.vpn.ui.look.HeroState
import org.novrin.vpn.ui.look.NovrinBrushes
import org.novrin.vpn.ui.look.NovrinColors
import org.novrin.vpn.ui.look.NovrinRadii
import org.novrin.vpn.ui.look.NovrinScaffold
import org.novrin.vpn.ui.look.NovrinSpace
import org.novrin.vpn.ui.look.NovrinSwitch
import org.novrin.vpn.ui.look.NovrinType
import org.novrin.vpn.ui.look.RoundActionButton
import org.novrin.vpn.ui.look.Status
import org.novrin.vpn.ui.look.StatusDot
import org.novrin.vpn.ui.look.motionSpec
import org.novrin.vpn.vpn.Notices

/** Material's expanded width class starts at 840dp: the location list sits beside the hero from there. */
private val EXPANDED_WIDTH = 840.dp
/** The round button's area below the tiles, at least (button 100 + its halo). */
private val ACTION_MIN = 136.dp

/** Surfshark's server list as the screens show it. */
data class ListState(
    val locations: List<Location>?,
    val fromCache: Boolean = false,
    val unavailable: Boolean = false,
    val error: IOException? = null,
    val refreshing: Boolean = false,
)

/**
 * Everything the VPN screens show. [chosen] and [lastLocation] are "Country – City" names;
 * [connectedAt] is when the tunnel came up, on [SystemClock.elapsedRealtime].
 */
data class VpnScreenState(
    val status: VpnStatus,
    val connectedAt: Long?,
    val chosen: String?,
    val lastLocation: String?,
    val reconnectLast: Boolean,
    val hasKey: Boolean,
    val nordInstalled: Boolean,
    val version: String,
    val list: ListState,
    val query: String,
)

class VpnActions(
    val connect: () -> Unit,
    val disconnect: () -> Unit,
    /** A location picked in the list. */
    val pick: (Location) -> Unit,
    val setQuery: (String) -> Unit,
    val retry: () -> Unit,
    val setReconnectLast: (Boolean) -> Unit,
    val importKey: () -> Unit,
    val removeKey: () -> Unit,
    val openVpnSettings: () -> Unit,
    val openNord: () -> Unit,
)

enum class Sheet { None, Location, Settings, KillSwitch }

@Composable
fun VpnScreen(state: VpnScreenState, actions: VpnActions, snackbar: SnackbarHostState, initialSheet: Sheet = Sheet.None) {
    var sheet by rememberSaveable { mutableStateOf(initialSheet) }
    var confirmRemove by rememberSaveable { mutableStateOf(false) }
    // The location in use while up (or on its way); the picked one, else the last one, while down.
    val shownName = inUse(state.status) ?: state.chosen ?: state.lastLocation
    val shown = shownName?.let { placeOf(it, state.list.locations) }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val wide = maxWidth >= EXPANDED_WIDTH
        val sheetMax = maxHeight * .8f
        // An open sheet is modal: what is behind it leaves the accessibility tree.
        NovrinScaffold(
            Modifier.blur(if (sheet != Sheet.None) 8.dp else 0.dp).then(if (sheet != Sheet.None) Modifier.clearAndSetSemantics {} else Modifier),
            topBar = { AppBar { sheet = Sheet.Settings } },
        ) {
            val tiles: @Composable () -> Unit = {
                Tiles(
                    state, shown,
                    onLocation = if (wide) null else ({ sheet = Sheet.Location }),
                    onKillSwitch = { sheet = Sheet.KillSwitch },
                    onKey = { if (state.hasKey) sheet = Sheet.Settings else actions.importKey() },
                    actions = actions,
                )
            }
            if (wide) {
                Row(Modifier.fillMaxSize().padding(horizontal = NovrinSpace.S24), horizontalArrangement = Arrangement.spacedBy(NovrinSpace.S24)) {
                    MainColumn(state, shown, actions, tiles, Modifier.weight(1f))
                    GlassCard(
                        Modifier.weight(1f).fillMaxHeight().padding(top = NovrinSpace.S8, bottom = NovrinSpace.S16),
                        radius = NovrinRadii.Hero, contentPadding = PaddingValues(NovrinSpace.S16),
                    ) {
                        Column { LocationPicker(state, shownName, actions, stringResource(R.string.locations_heading), onClose = null) {} }
                    }
                }
            } else {
                MainColumn(state, shown, actions, tiles, Modifier.padding(horizontal = NovrinSpace.Gutter))
            }
        }
        SheetOverlay(sheet, sheetMax, onDismiss = { sheet = Sheet.None }) { which ->
            when (which) {
                Sheet.Location -> LocationPicker(state, shownName, actions, stringResource(R.string.tile_location), onClose = { sheet = Sheet.None }) {
                    sheet = Sheet.None
                }
                Sheet.Settings -> SettingsContent(state, actions, onRemove = { confirmRemove = true }) { sheet = Sheet.None }
                Sheet.KillSwitch -> KillSwitchContent(actions) { sheet = Sheet.None }
                Sheet.None -> {}
            }
        }
        SnackbarHost(snackbar, Modifier.align(Alignment.BottomCenter).windowInsetsPadding(WindowInsets.safeDrawing)) {
            Snackbar(it, containerColor = Color(0xFF1B2358), contentColor = NovrinColors.Text, shape = RoundedCornerShape(NovrinRadii.Row))
        }
    }
    if (confirmRemove) {
        AlertDialog(
            onDismissRequest = { confirmRemove = false },
            title = { Text(stringResource(R.string.key_remove_title)) },
            text = { Text(stringResource(R.string.key_remove_text)) },
            confirmButton = { TextButton(onClick = { confirmRemove = false; actions.removeKey() }) { Text(stringResource(R.string.remove)) } },
            dismissButton = { TextButton(onClick = { confirmRemove = false }) { Text(stringResource(R.string.cancel)) } },
            containerColor = Color(0xFF1B2358),
        )
    }
}

@Composable
private fun AppBar(onSettings: () -> Unit) {
    Row(Modifier.fillMaxWidth().height(56.dp).padding(horizontal = NovrinSpace.Gutter), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(28.dp).clip(RoundedCornerShape(8.dp)), contentAlignment = Alignment.Center) {
            Image(painterResource(R.drawable.ic_launcher_background), null, Modifier.requiredSize(42.dp))
            Image(painterResource(R.drawable.ic_launcher_foreground), null, Modifier.requiredSize(42.dp))
        }
        Spacer(Modifier.width(10.dp))
        Text(stringResource(R.string.app_name), Modifier.weight(1f), style = NovrinType.AppBar)
        val settings = stringResource(R.string.settings)
        SquareButton(Glyph.Gear, settings, onClick = onSettings)
    }
}

/**
 * A button whose touch target is at least 48 dp around a smaller [content]; the press shows
 * inside the content (it gets the indication modifier), not over the whole target.
 */
@Composable
private fun TouchTarget(
    onClick: () -> Unit,
    description: String? = null,
    enabled: Boolean = true,
    content: @Composable (indication: Modifier) -> Unit,
) {
    val source = remember { MutableInteractionSource() }
    Box(
        Modifier.requiredSizeIn(minWidth = 48.dp, minHeight = 48.dp)
            .clickable(source, null, enabled = enabled, role = Role.Button, onClick = onClick)
            .then(if (description != null) Modifier.semantics { contentDescription = description } else Modifier),
        contentAlignment = Alignment.Center,
    ) { content(Modifier.indication(source, LocalIndication.current)) }
}

/** The 40 dp glass square of the app bar and sheet headers, in a 48 dp touch target. */
@Composable
private fun SquareButton(glyph: Glyph, description: String, enabled: Boolean = true, onClick: () -> Unit) {
    val shape = RoundedCornerShape(NovrinRadii.Button)
    TouchTarget(onClick, description, enabled) { indication ->
        Box(
            Modifier.size(40.dp).clip(shape).background(NovrinColors.IconButton, shape).border(1.dp, NovrinColors.Hairline, shape).then(indication),
            contentAlignment = Alignment.Center,
        ) { GlyphIcon(glyph, size = 18.dp, color = if (enabled) NovrinColors.Text else NovrinColors.Text3) }
    }
}

/** Hero and tiles on top, the round button centred in what is left (scrolls when the screen is short). */
@Composable
private fun MainColumn(state: VpnScreenState, shown: Place?, actions: VpnActions, tiles: @Composable () -> Unit, modifier: Modifier) {
    BoxWithConstraints(modifier.fillMaxSize()) {
        val viewport = maxHeight
        Layout(
            content = {
                Column(Modifier.padding(top = NovrinSpace.S8), verticalArrangement = Arrangement.spacedBy(NovrinSpace.S12)) {
                    Hero(state, shown)
                    tiles()
                }
                Box(contentAlignment = Alignment.Center) { ActionButton(state, actions) }
            },
            modifier = Modifier.verticalScroll(rememberScrollState()),
        ) { measurables, c ->
            val top = measurables[0].measure(c.copy(minHeight = 0, maxHeight = Constraints.Infinity))
            val actionHeight = maxOf(ACTION_MIN.roundToPx(), viewport.roundToPx() - top.height)
            val action = measurables[1].measure(Constraints.fixed(c.maxWidth, actionHeight))
            layout(c.maxWidth, top.height + actionHeight) {
                top.place(0, 0)
                action.place(0, top.height)
            }
        }
    }
}

@Composable
private fun ActionButton(state: VpnScreenState, actions: VpnActions) {
    when (state.status) {
        is VpnStatus.Connected -> RoundActionButton(stringResource(R.string.disconnect), ActionMode.Connected, actions.disconnect, progress = 1f)
        is VpnStatus.Connecting -> RoundActionButton(stringResource(R.string.cancel), ActionMode.Running, actions.disconnect, progress = .5f)
        else -> RoundActionButton(stringResource(R.string.connect), ActionMode.Idle, actions.connect)
    }
}

@Composable
private fun Hero(state: VpnScreenState, shown: Place?) {
    val status = state.status
    val hero = when (status) {
        is VpnStatus.Connected -> HeroState.Connected
        is VpnStatus.Connecting -> HeroState.Connecting
        else -> HeroState.Off
    }
    val shape = RoundedCornerShape(NovrinRadii.Hero)
    Box(
        Modifier.fillMaxWidth().heightIn(min = 284.dp).clip(shape)
            .drawBehind { NovrinBrushes.hero(hero).forEach { drawRect(it) } }
            .border(1.dp, NovrinColors.GlassBorder, shape),
    ) {
        // Larger text grows the card and shrinks the globe, so no line is cut.
        val globe = 144.dp / LocalDensity.current.fontScale.coerceAtLeast(1f)
        Column(
            Modifier.fillMaxWidth().padding(start = NovrinSpace.S16, end = NovrinSpace.S16, bottom = NovrinSpace.S12),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Spacer(Modifier.height(NovrinSpace.S12))
            GlobeEmblem(hero, size = globe)
            Spacer(Modifier.height(10.dp))
            val line = NovrinType.Body.copy(color = NovrinColors.Text.copy(alpha = .86f), textAlign = TextAlign.Center)
            when (status) {
                is VpnStatus.Connected -> {
                    val place = placeOf(status.location, state.list.locations)
                    Text(stringResource(R.string.hero_connected, place.label), style = NovrinType.HeroTitle, textAlign = TextAlign.Center)
                    Spacer(Modifier.height(2.dp))
                    Text(stringResource(R.string.hero_through, place.country), style = line)
                    state.connectedAt?.let {
                        Spacer(Modifier.height(4.dp))
                        ConnectedFor(it, line)
                    }
                }
                is VpnStatus.Connecting -> {
                    val place = placeOf(status.location, state.list.locations)
                    Text(stringResource(R.string.status_connecting_short), style = NovrinType.HeroTitle)
                    Spacer(Modifier.height(2.dp))
                    Text(flagged(place), style = line)
                }
                else -> {
                    Text(stringResource(R.string.hero_off), style = NovrinType.HeroTitle)
                    Spacer(Modifier.height(2.dp))
                    if (status is VpnStatus.Failed) {
                        Text(stringResource(Notices.failureText(status.failure)), style = line.copy(color = NovrinColors.Attention))
                        Spacer(Modifier.height(4.dp))
                    }
                    Text(shown?.let { stringResource(R.string.hero_selected, flagged(it)) } ?: stringResource(R.string.hero_choose), style = line)
                }
            }
        }
    }
}

/** "connected for mm:ss", ticking each second while the app is in the foreground (started). */
@Composable
private fun ConnectedFor(since: Long, style: TextStyle) {
    val elapsed = { (SystemClock.elapsedRealtime() - since).coerceAtLeast(0) / 1000 }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val seconds by produceState(elapsed(), since, lifecycle) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) { value = elapsed(); delay(1000 - (SystemClock.elapsedRealtime() - since) % 1000) }
        }
    }
    Text(stringResource(R.string.hero_for, clock(seconds)), style = style)
}

private fun flagged(p: Place) = listOf(p.flag, p.label).filter { it.isNotEmpty() }.joinToString(" ")

@Composable
private fun TileLabel(text: String) = Text(text, style = NovrinType.TileLabel, maxLines = 1, overflow = TextOverflow.Ellipsis)

@Composable
private fun Tiles(
    state: VpnScreenState,
    shown: Place?,
    onLocation: (() -> Unit)?,
    onKillSwitch: () -> Unit,
    onKey: () -> Unit,
    actions: VpnActions,
) {
    val pad = PaddingValues(horizontal = NovrinSpace.S12, vertical = NovrinSpace.S8)
    Column(verticalArrangement = Arrangement.spacedBy(NovrinSpace.TileGap)) {
        GlassCard(Modifier.fillMaxWidth().heightIn(min = 76.dp), contentPadding = pad, onClick = onLocation) {
            Row(Modifier.fillMaxWidth().align(Alignment.CenterStart), verticalAlignment = Alignment.CenterVertically) {
                FlagDisc(shown?.flag.orEmpty(), 44.dp)
                Spacer(Modifier.width(NovrinSpace.S12))
                Column(Modifier.weight(1f)) {
                    TileLabel(stringResource(R.string.tile_location))
                    Text(shown?.label ?: stringResource(R.string.tile_location_none), style = NovrinType.TileValue, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    if (shown != null) Text(stringResource(R.string.tile_location_note), style = NovrinType.Caption)
                }
                if (onLocation != null) GlyphIcon(Glyph.Chevron, size = 16.dp)
            }
        }
        // The whole tile is the switch: TalkBack reads its label, what it does, then "switch, on".
        GlassCard(
            Modifier.fillMaxWidth().heightIn(min = 60.dp).clip(RoundedCornerShape(NovrinRadii.Tile))
                .toggleable(state.reconnectLast, role = Role.Switch, onValueChange = actions.setReconnectLast),
            contentPadding = pad,
        ) {
            Row(Modifier.fillMaxWidth().align(Alignment.CenterStart), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    TileLabel(stringResource(R.string.reconnect_last))
                    Text(stringResource(R.string.reconnect_last_text), style = NovrinType.Caption)
                    val last = state.lastLocation?.let { placeOf(it, state.list.locations).country }
                    Text(last?.let { stringResource(R.string.tile_last, it) } ?: stringResource(R.string.tile_last_none), style = NovrinType.Caption)
                }
                Spacer(Modifier.width(NovrinSpace.S12))
                NovrinSwitch(state.reconnectLast, onCheckedChange = null)
            }
        }
        GlassCard(Modifier.fillMaxWidth().heightIn(min = 60.dp), contentPadding = pad, onClick = onKillSwitch) {
            Row(Modifier.fillMaxWidth().align(Alignment.CenterStart), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    TileLabel(stringResource(R.string.killswitch_heading))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        StatusDot(Status.Unknown, size = 6.dp)
                        Spacer(Modifier.width(6.dp))
                        Text(stringResource(R.string.tile_killswitch), style = NovrinType.Caption)
                    }
                }
                GlyphIcon(Glyph.Chevron, size = 16.dp)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(NovrinSpace.TileGap)) {
            GlassCard(Modifier.weight(1f).heightIn(min = 66.dp), contentPadding = pad, onClick = onKey) {
                Column(Modifier.align(Alignment.CenterStart)) {
                    TileLabel(stringResource(R.string.key_heading))
                    Spacer(Modifier.height(2.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        if (state.hasKey) {
                            CheckBadge()
                            Spacer(Modifier.width(6.dp))
                            Text(stringResource(R.string.tile_key_imported), style = NovrinType.TileValue.copy(fontSize = 15.sp, lineHeight = 20.sp))
                        } else {
                            Text(stringResource(R.string.key_import), style = NovrinType.TileValue.copy(fontSize = 15.sp, lineHeight = 20.sp, color = NovrinColors.Focus))
                        }
                    }
                }
            }
            if (state.nordInstalled) {
                GlassCard(Modifier.weight(1f).heightIn(min = 66.dp), contentPadding = pad, onClick = actions.openNord) {
                    Column(Modifier.align(Alignment.CenterStart)) {
                        TileLabel(stringResource(R.string.nord_heading))
                        Spacer(Modifier.height(2.dp))
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(stringResource(R.string.tile_nord), style = NovrinType.BodyStrong.copy(color = NovrinColors.Text2))
                            Spacer(Modifier.width(6.dp))
                            GlyphIcon(Glyph.External, size = 14.dp)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun FlagDisc(flag: String, size: Dp) {
    Box(
        Modifier.size(size).clip(CircleShape).background(Color(0x14FFFFFF), CircleShape).border(1.dp, NovrinColors.Hairline, CircleShape),
        contentAlignment = Alignment.Center,
    ) { if (flag.isNotEmpty()) Text(flag, fontSize = (size.value * .5f).sp) }
}

@Composable
private fun CheckBadge() {
    Box(Modifier.size(18.dp).background(NovrinColors.Ok, CircleShape), contentAlignment = Alignment.Center) {
        GlyphIcon(Glyph.Check, size = 14.dp, color = NovrinColors.Base2, stroke = 3f)
    }
}

/**
 * A bottom sheet over a scrim: Sheet fill, top radius 28, handle, at most [maxHeight] tall. Back,
 * a tap on the scrim or the sheet's close button closes it; TalkBack skips the scrim and uses the button.
 */
@Composable
private fun BoxScope.SheetOverlay(sheet: Sheet, maxHeight: Dp, onDismiss: () -> Unit, content: @Composable ColumnScope.(Sheet) -> Unit) {
    var last by remember { mutableStateOf(sheet) }
    if (sheet != Sheet.None) last = sheet
    val visible = sheet != Sheet.None
    BackHandler(visible, onDismiss)
    AnimatedVisibility(visible, enter = fadeIn(motionSpec(tween(250))), exit = fadeOut(motionSpec(tween(200)))) {
        Box(
            Modifier.fillMaxSize().background(NovrinColors.Scrim)
                .clickable(remember { MutableInteractionSource() }, null, onClick = onDismiss).clearAndSetSemantics {},
        )
    }
    AnimatedVisibility(
        visible, Modifier.align(Alignment.BottomCenter),
        enter = slideInVertically(motionSpec(tween(320))) { it },
        exit = slideOutVertically(motionSpec(tween(220))) { it },
    ) {
        val shape = RoundedCornerShape(topStart = NovrinRadii.Sheet, topEnd = NovrinRadii.Sheet)
        val tall = last == Sheet.Location
        Column(
            Modifier.widthIn(max = 600.dp).fillMaxWidth()
                .then(if (tall) Modifier.height(maxHeight) else Modifier.heightIn(max = maxHeight))
                .clip(shape).background(NovrinBrushes.Sheet, shape).border(1.dp, NovrinColors.SheetBorder, shape)
                .pointerInput(Unit) { detectTapGestures { } } // taps on the sheet stay on it
                .windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Bottom + WindowInsetsSides.Horizontal))
                .padding(horizontal = 22.dp),
        ) {
            Box(Modifier.fillMaxWidth().padding(top = 8.dp, bottom = 10.dp), contentAlignment = Alignment.Center) {
                Box(Modifier.size(40.dp, 4.dp).background(Color(0x40FFFFFF), CircleShape))
            }
            content(last)
        }
    }
}

@Composable
private fun SheetHeader(title: String, onClose: (() -> Unit)?, extra: @Composable () -> Unit = {}) {
    Row(
        Modifier.fillMaxWidth().padding(bottom = NovrinSpace.S12),
        horizontalArrangement = Arrangement.spacedBy(4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(title, Modifier.weight(1f), style = NovrinType.SheetTitle)
        extra()
        if (onClose != null) SquareButton(Glyph.Close, stringResource(R.string.close), onClick = onClose)
    }
}

/** Search, the list's state and the locations; [onPicked] runs after a pick (closes the sheet). */
@Composable
private fun ColumnScope.LocationPicker(
    state: VpnScreenState,
    selected: String?,
    actions: VpnActions,
    title: String,
    onClose: (() -> Unit)?,
    onPicked: () -> Unit,
) {
    val list = state.list
    SheetHeader(title, onClose) {
        SquareButton(Glyph.Refresh, stringResource(R.string.locations_refresh), enabled = !list.refreshing, onClick = actions.retry)
    }
    SearchField(state.query, actions.setQuery)
    val note: @Composable (String, Boolean) -> Unit = { text, retry ->
        Row(Modifier.fillMaxWidth().padding(top = NovrinSpace.S12), verticalAlignment = Alignment.CenterVertically) {
            Text(text, Modifier.weight(1f), style = NovrinType.Body.copy(color = NovrinColors.Text2))
            if (retry) {
                Spacer(Modifier.width(NovrinSpace.S12))
                GhostButton(stringResource(R.string.locations_retry), enabled = !list.refreshing, onClick = actions.retry)
            }
        }
    }
    when {
        list.locations == null && list.unavailable -> {
            val (text, arg) = listFailureText(list.error)
            note(if (arg == null) stringResource(text) else stringResource(text, arg), true)
        }
        list.locations == null -> note(stringResource(R.string.locations_loading), false)
        list.fromCache && list.unavailable -> note(stringResource(R.string.locations_cached), true)
    }
    if (!state.hasKey) note(stringResource(R.string.locations_need_key), false)
    val shown = ServerList.search(list.locations.orEmpty(), state.query)
    if (list.locations != null && shown.isEmpty()) note(stringResource(R.string.locations_none_match), false)
    LazyColumn(Modifier.weight(1f).padding(top = NovrinSpace.S12), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        items(shown, key = { it.name }) { loc ->
            LocationRow(loc, loc.name == selected) { actions.pick(loc); onPicked() }
        }
    }
}

@Composable
private fun SearchField(query: String, onChange: (String) -> Unit) {
    // The 44 dp field is drawn inside a 48 dp row, so the clear button's touch target fits whole.
    Row(
        Modifier.fillMaxWidth().height(48.dp)
            .drawBehind {
                val inset = 2.dp.toPx()
                val r = NovrinRadii.Search.toPx()
                val fieldSize = size.copy(height = size.height - 2 * inset)
                val topLeft = Offset(0f, inset)
                val corner = CornerRadius(r, r)
                drawRoundRect(Color(0x0FFFFFFF), topLeft, fieldSize, corner)
                val half = .5.dp.toPx()
                drawRoundRect(
                    NovrinColors.Hairline, topLeft.copy(half, inset + half), fieldSize.copy(fieldSize.width - 2 * half, fieldSize.height - 2 * half),
                    CornerRadius(r - half, r - half), style = Stroke(1.dp.toPx()),
                )
            }
            .padding(start = NovrinSpace.S12, end = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        GlyphIcon(Glyph.Search, size = 16.dp, color = NovrinColors.Text3)
        Spacer(Modifier.width(10.dp))
        Box(Modifier.weight(1f)) {
            if (query.isEmpty()) Text(stringResource(R.string.locations_search), style = NovrinType.Body.copy(color = NovrinColors.Text3))
            BasicTextField(
                query, onChange, Modifier.fillMaxWidth(), singleLine = true,
                textStyle = NovrinType.Body, cursorBrush = SolidColor(NovrinColors.Focus),
            )
        }
        if (query.isNotEmpty()) {
            val clear = stringResource(R.string.locations_clear)
            TouchTarget({ onChange("") }, clear) { indication ->
                Box(Modifier.size(32.dp).clip(CircleShape).then(indication), contentAlignment = Alignment.Center) { GlyphIcon(Glyph.Close, size = 14.dp) }
            }
        }
    }
}

@Composable
private fun LocationRow(loc: Location, selected: Boolean, onClick: () -> Unit) {
    val shape = RoundedCornerShape(NovrinRadii.Row)
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp).clip(shape)
            .background(if (selected) Color(0x733554D1) else Color.Transparent, shape)
            .clickable(onClick = onClick).padding(horizontal = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        FlagDisc(flagEmoji(loc.countryCode), 40.dp)
        Spacer(Modifier.width(NovrinSpace.S12))
        Column(Modifier.weight(1f)) {
            Text(loc.country, style = NovrinType.BodyStrong, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(loc.city, style = NovrinType.Caption.copy(color = NovrinColors.Text2), maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Canvas(Modifier.size(20.dp)) {
            val r = size.minDimension / 2f
            if (selected) {
                drawCircle(NovrinColors.Ok, r - 1.dp.toPx(), style = Stroke(2.dp.toPx()))
                drawCircle(NovrinColors.Ok, r * .45f)
            } else drawCircle(NovrinColors.DotRim, r - 1.dp.toPx(), style = Stroke(1.5.dp.toPx()))
        }
    }
}

@Composable
private fun GhostButton(label: String, enabled: Boolean = true, onClick: () -> Unit) {
    val shape = RoundedCornerShape(NovrinRadii.Button)
    TouchTarget(onClick, enabled = enabled) { indication ->
        Box(
            Modifier.heightIn(min = 36.dp).clip(shape).background(NovrinColors.IconButton, shape).border(1.dp, NovrinColors.Hairline, shape)
                .then(indication).padding(horizontal = 14.dp),
            contentAlignment = Alignment.Center,
        ) { Text(label, style = NovrinType.Button.copy(color = if (enabled) NovrinColors.Text else NovrinColors.Text3)) }
    }
}

/** One row of a settings group: title, optional caption, optional trailing content. */
@Composable
private fun SettingRow(title: String, caption: String? = null, titleColor: Color = NovrinColors.Text, onClick: (() -> Unit)? = null, trailing: @Composable () -> Unit = {}) {
    Row(
        Modifier.fillMaxWidth().then(if (onClick != null) Modifier.clickable(role = Role.Button, onClick = onClick) else Modifier)
            .padding(horizontal = 15.dp, vertical = 13.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(title, style = NovrinType.BodyStrong.copy(color = titleColor))
            if (caption != null) Text(caption, style = NovrinType.Caption.copy(color = NovrinColors.Text2))
        }
        Spacer(Modifier.width(NovrinSpace.S12))
        trailing()
    }
}

@Composable
private fun SettingsGroup(content: @Composable ColumnScope.() -> Unit) {
    val shape = RoundedCornerShape(NovrinRadii.ListGroup)
    Column(Modifier.fillMaxWidth().clip(shape).background(NovrinColors.ListGroup, shape).border(1.dp, NovrinColors.Hairline, shape), content = content)
}

@Composable
private fun Divider() = Box(Modifier.fillMaxWidth().height(1.dp).background(NovrinColors.ListDivider))

@Composable
private fun ColumnScope.SettingsContent(state: VpnScreenState, actions: VpnActions, onRemove: () -> Unit, onClose: () -> Unit) {
    SheetHeader(stringResource(R.string.settings), onClose)
    Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(bottom = NovrinSpace.S16)) {
        SettingsGroup {
            SettingRow(
                stringResource(R.string.key_heading),
                stringResource(if (state.hasKey) R.string.key_saved else R.string.key_none),
            ) { GhostButton(stringResource(if (state.hasKey) R.string.key_replace else R.string.key_import), onClick = actions.importKey) }
            if (state.hasKey) {
                Divider()
                SettingRow(stringResource(R.string.key_remove), titleColor = NovrinColors.Bad, onClick = onRemove)
            }
            Divider()
            SettingRow(stringResource(R.string.killswitch_heading), stringResource(R.string.killswitch_text)) {
                GhostButton(stringResource(R.string.killswitch_open), onClick = actions.openVpnSettings)
            }
            Divider()
            SettingRow(stringResource(R.string.about_app)) {
                Text(stringResource(R.string.about_version, state.version), style = NovrinType.Body.copy(color = NovrinColors.Text2))
            }
        }
        Text(stringResource(R.string.about_text), Modifier.padding(top = NovrinSpace.S12, start = 4.dp, end = 4.dp), style = NovrinType.Caption)
    }
}

@Composable
private fun ColumnScope.KillSwitchContent(actions: VpnActions, onClose: () -> Unit) {
    SheetHeader(stringResource(R.string.killswitch_heading), onClose)
    Text(stringResource(R.string.killswitch_text), Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()), style = NovrinType.Body.copy(color = NovrinColors.Text2))
    val shape = RoundedCornerShape(NovrinRadii.Button)
    Box(
        Modifier.padding(vertical = NovrinSpace.S24).fillMaxWidth().height(48.dp).clip(shape).background(NovrinBrushes.Accent, shape)
            .clickable(role = Role.Button) { actions.openVpnSettings() },
        contentAlignment = Alignment.Center,
    ) { Text(stringResource(R.string.killswitch_open), style = NovrinType.Button.copy(color = Color.White)) }
}
