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
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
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
import kotlinx.coroutines.delay
import org.novrin.vpn.R
import org.novrin.vpn.core.LastProfile
import org.novrin.vpn.core.LastProfileState
import org.novrin.vpn.core.ProfileSummary
import org.novrin.vpn.core.VpnStatus
import org.novrin.vpn.ui.look.ActionMode
import org.novrin.vpn.ui.look.GlassCard
import org.novrin.vpn.ui.look.GlobeEmblem
import org.novrin.vpn.ui.look.HeroState
import org.novrin.vpn.ui.look.LayoutSpring
import org.novrin.vpn.ui.look.motionSpec
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateDpAsState
import org.novrin.vpn.ui.look.LocalStyle
import org.novrin.vpn.ui.look.NovrinStyle
import org.novrin.vpn.ui.look.accentBrush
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

/** Material's expanded width class starts at 840dp: the profiles sit beside the hero from there. */
private val EXPANDED_WIDTH = 840.dp
/** The round button's area below the tiles, at least (button 100 + its halo). */
private val ACTION_MIN = 136.dp

/**
 * Everything the VPN screens show. [chosen] (picked this session) and [lastProfile] are profile
 * names; [connectedAt] is when the tunnel came up, on [SystemClock.elapsedRealtime].
 */
data class VpnScreenState(
    val status: VpnStatus,
    val connectedAt: Long?,
    val profiles: List<ProfileSummary>,
    val chosen: String?,
    val lastProfile: String?,
    val reconnectLast: Boolean,
    val version: String,
    /** The stored profiles cannot be opened now: say so, not the empty state. */
    val profilesUnreadable: Boolean = false,
)

class VpnActions(
    val connect: () -> Unit,
    val disconnect: () -> Unit,
    /** A profile picked in the list. */
    val pick: (ProfileSummary) -> Unit,
    val setReconnectLast: (Boolean) -> Unit,
    val importFile: () -> Unit,
    val scanQr: () -> Unit,
    /** Removes the named profile (after the screen's confirm). */
    val remove: (String) -> Unit,
    val openVpnSettings: () -> Unit,
    /** A colour style picked in Settings. */
    val setStyle: (NovrinStyle) -> Unit = {},
)

enum class Sheet { None, Profiles, Settings, KillSwitch }

/** With no profile to show: how to add one, or that the stored ones cannot be opened now. */
internal fun emptyText(state: VpnScreenState): Int = if (state.profilesUnreadable) R.string.profiles_unreadable else R.string.profiles_empty

/** The profile the tunnel is up on or on its way to; null while it is down. */
internal fun inUse(status: VpnStatus): String? = when (status) {
    is VpnStatus.Connected -> status.profile
    is VpnStatus.Connecting -> status.profile
    else -> null
}

/**
 * The profile Home shows and Connect uses: the one in use, else the one picked this session, else
 * Quick Connect's (the last one when "Reconnect to my last profile" is on, else the first); null with none stored.
 */
internal fun shownProfile(state: VpnScreenState): ProfileSummary? {
    val name = inUse(state.status) ?: state.chosen
    return state.profiles.firstOrNull { it.name == name }
        ?: LastProfile.pick(LastProfileState(state.reconnectLast, state.lastProfile), state.profiles.map { it.name })
            ?.let { n -> state.profiles.firstOrNull { it.name == n } }
}

@Composable
fun VpnScreen(state: VpnScreenState, actions: VpnActions, snackbar: SnackbarHostState, initialSheet: Sheet = Sheet.None) {
    var sheet by rememberSaveable { mutableStateOf(initialSheet) }
    var confirmRemove by rememberSaveable { mutableStateOf<String?>(null) }
    val shown = shownProfile(state)
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val wide = maxWidth >= EXPANDED_WIDTH
        val sheetMax = maxHeight * .8f
        // An open sheet is modal: what is behind it leaves the accessibility tree.
        NovrinScaffold(
            Modifier.blur(if (sheet != Sheet.None) 8.dp else 0.dp).then(if (sheet != Sheet.None) Modifier.clearAndSetSemantics {} else Modifier),
            topBar = { AppBar { sheet = Sheet.Settings } },
        ) {
            // The hero grows and the tiles tighten while connecting, connected or picking a profile.
            val expanded = state.status is VpnStatus.Connecting || state.status is VpnStatus.Connected || sheet == Sheet.Profiles
            val tiles: @Composable () -> Unit = {
                Tiles(
                    state, shown, expanded,
                    onProfiles = if (wide) null else ({ sheet = Sheet.Profiles }),
                    onKillSwitch = { sheet = Sheet.KillSwitch },
                    actions = actions,
                )
            }
            if (wide) {
                Row(Modifier.fillMaxSize().padding(horizontal = NovrinSpace.S24), horizontalArrangement = Arrangement.spacedBy(NovrinSpace.S24)) {
                    MainColumn(state, shown, expanded, actions, tiles, Modifier.weight(1f))
                    GlassCard(
                        Modifier.weight(1f).fillMaxHeight().padding(top = NovrinSpace.S8, bottom = NovrinSpace.S16),
                        radius = NovrinRadii.Hero, contentPadding = PaddingValues(NovrinSpace.S16),
                    ) {
                        Column { ProfilesContent(state, shown?.name, actions, onClose = null, onRemove = { confirmRemove = it }) {} }
                    }
                }
            } else {
                MainColumn(state, shown, expanded, actions, tiles, Modifier.padding(horizontal = NovrinSpace.Gutter))
            }
        }
        SheetOverlay(sheet, sheetMax, onDismiss = { sheet = Sheet.None }) { which ->
            when (which) {
                Sheet.Profiles -> ProfilesContent(state, shown?.name, actions, onClose = { sheet = Sheet.None }, onRemove = { confirmRemove = it }) {
                    sheet = Sheet.None
                }
                Sheet.Settings -> SettingsContent(state, actions) { sheet = Sheet.None }
                Sheet.KillSwitch -> KillSwitchContent(actions) { sheet = Sheet.None }
                Sheet.None -> {}
            }
        }
        SnackbarHost(snackbar, Modifier.align(Alignment.BottomCenter).windowInsetsPadding(WindowInsets.safeDrawing)) {
            Snackbar(it, containerColor = Color(0xFF1B2358), contentColor = NovrinColors.Text, shape = RoundedCornerShape(NovrinRadii.Row))
        }
    }
    confirmRemove?.let { name ->
        AlertDialog(
            onDismissRequest = { confirmRemove = null },
            title = { Text(stringResource(R.string.profile_remove_title, name)) },
            text = { Text(stringResource(R.string.profile_remove_text)) },
            confirmButton = { TextButton(onClick = { confirmRemove = null; actions.remove(name) }) { Text(stringResource(R.string.remove)) } },
            dismissButton = { TextButton(onClick = { confirmRemove = null }) { Text(stringResource(R.string.cancel)) } },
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
private fun MainColumn(state: VpnScreenState, shown: ProfileSummary?, expanded: Boolean, actions: VpnActions, tiles: @Composable () -> Unit, modifier: Modifier) {
    BoxWithConstraints(modifier.fillMaxSize()) {
        val viewport = maxHeight
        Layout(
            content = {
                Column(Modifier.padding(top = NovrinSpace.S8), verticalArrangement = Arrangement.spacedBy(NovrinSpace.S12)) {
                    Hero(state, shown, expanded)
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
private fun Hero(state: VpnScreenState, shown: ProfileSummary?, expanded: Boolean) {
    val status = state.status
    val hero = when (status) {
        is VpnStatus.Connected -> HeroState.Connected
        is VpnStatus.Connecting -> HeroState.Connecting
        else -> HeroState.Off
    }
    val shape = RoundedCornerShape(NovrinRadii.Hero)
    val palette = LocalStyle.current.palette
    val heroMin by animateDpAsState(if (expanded) 312.dp else 284.dp, motionSpec(LayoutSpring), label = "hero")
    Box(
        Modifier.fillMaxWidth().heightIn(min = heroMin).clip(shape)
            .drawBehind { NovrinBrushes.hero(hero, palette).forEach { drawRect(it) } }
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
            // TalkBack reads the state line when it changes (not the ticking clock below it).
            val title = Modifier.semantics { liveRegion = LiveRegionMode.Polite }
            val server: @Composable (ProfileSummary) -> Unit = { Text(stringResource(R.string.hero_profile, it.name, it.host), style = line) }
            when (status) {
                is VpnStatus.Connected -> {
                    Text(stringResource(R.string.hero_connected, status.profile), title, style = NovrinType.HeroTitle, textAlign = TextAlign.Center)
                    Spacer(Modifier.height(2.dp))
                    shown?.let { Text(stringResource(R.string.hero_server, it.host), style = line) }
                    state.connectedAt?.let {
                        Spacer(Modifier.height(4.dp))
                        ConnectedFor(it, line)
                    }
                }
                is VpnStatus.Connecting -> {
                    Text(stringResource(R.string.status_connecting_short), title, style = NovrinType.HeroTitle)
                    Spacer(Modifier.height(2.dp))
                    if (shown != null) server(shown) else Text(status.profile, style = line)
                }
                else -> {
                    Text(stringResource(R.string.hero_off), title, style = NovrinType.HeroTitle)
                    Spacer(Modifier.height(2.dp))
                    if (status is VpnStatus.Failed) {
                        Text(stringResource(Notices.failureText(status.failure)), style = line.copy(color = NovrinColors.Attention))
                        Spacer(Modifier.height(4.dp))
                    }
                    if (shown != null) server(shown) else Text(stringResource(emptyText(state)), style = line)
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


@Composable
private fun TileLabel(text: String) = Text(text, style = NovrinType.TileLabel, maxLines = 1, overflow = TextOverflow.Ellipsis)

@Composable
private fun Tiles(state: VpnScreenState, shown: ProfileSummary?, expanded: Boolean, onProfiles: (() -> Unit)?, onKillSwitch: () -> Unit, actions: VpnActions) {
    val pad = PaddingValues(horizontal = NovrinSpace.S12, vertical = NovrinSpace.S8)
    val profileMin by animateDpAsState(if (expanded) 64.dp else 76.dp, motionSpec(LayoutSpring), label = "tile")
    val tileMin by animateDpAsState(if (expanded) 52.dp else 60.dp, motionSpec(LayoutSpring), label = "tiles")
    Column(Modifier.animateContentSize(motionSpec(androidx.compose.animation.core.spring(.65f, 300f))), verticalArrangement = Arrangement.spacedBy(NovrinSpace.TileGap)) {
        GlassCard(Modifier.fillMaxWidth().heightIn(min = profileMin), contentPadding = pad, onClick = onProfiles) {
            Row(Modifier.fillMaxWidth().align(Alignment.CenterStart), verticalAlignment = Alignment.CenterVertically) {
                ProfileDisc(shown?.name, 44.dp)
                Spacer(Modifier.width(NovrinSpace.S12))
                Column(Modifier.weight(1f)) {
                    TileLabel(stringResource(R.string.profile_tile))
                    Text(shown?.name ?: stringResource(R.string.profile_none), style = NovrinType.TileValue, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(shown?.host ?: stringResource(R.string.profile_none_note), style = NovrinType.Caption, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                if (onProfiles != null) GlyphIcon(Glyph.Chevron, size = 16.dp)
            }
        }
        // The whole tile is the switch: TalkBack reads its label, what it does, then "switch, on".
        GlassCard(
            Modifier.fillMaxWidth().heightIn(min = tileMin).clip(RoundedCornerShape(NovrinRadii.Tile))
                .toggleable(state.reconnectLast, role = Role.Switch, onValueChange = actions.setReconnectLast),
            contentPadding = pad,
        ) {
            Row(Modifier.fillMaxWidth().align(Alignment.CenterStart), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    TileLabel(stringResource(R.string.reconnect_last))
                    Text(stringResource(R.string.reconnect_last_text), style = NovrinType.Caption)
                    Text(state.lastProfile?.let { stringResource(R.string.tile_last, it) } ?: stringResource(R.string.tile_last_none), style = NovrinType.Caption)
                }
                Spacer(Modifier.width(NovrinSpace.S12))
                NovrinSwitch(state.reconnectLast, onCheckedChange = null)
            }
        }
        GlassCard(Modifier.fillMaxWidth().heightIn(min = tileMin), contentPadding = pad, onClick = onKillSwitch) {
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
    }
}

/** A round disc with the profile's first letter. */
@Composable
private fun ProfileDisc(name: String?, size: Dp) {
    Box(
        Modifier.size(size).clip(CircleShape).background(Color(0x14FFFFFF), CircleShape).border(1.dp, NovrinColors.Hairline, CircleShape),
        contentAlignment = Alignment.Center,
    ) { if (!name.isNullOrEmpty()) Text(name.take(1).uppercase(), style = NovrinType.BodyStrong, fontSize = (size.value * .4f).sp) }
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
        Column(
            Modifier.widthIn(max = 600.dp).fillMaxWidth()
                .heightIn(max = maxHeight)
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

/**
 * The stored profiles (the selected one is the one Home shows), Import file and Scan QR code, or
 * the empty state; [onPicked] runs after a pick (closes the sheet), [onRemove] asks to confirm.
 */
@Composable
private fun ColumnScope.ProfilesContent(
    state: VpnScreenState,
    selected: String?,
    actions: VpnActions,
    onClose: (() -> Unit)?,
    onRemove: (String) -> Unit,
    onPicked: () -> Unit,
) {
    SheetHeader(stringResource(R.string.profiles_heading), onClose)
    if (state.profiles.isEmpty()) {
        Text(stringResource(emptyText(state)), Modifier.padding(bottom = NovrinSpace.S12), style = NovrinType.Body.copy(color = NovrinColors.Text2))
    }
    LazyColumn(Modifier.weight(1f, fill = false), verticalArrangement = Arrangement.spacedBy(2.dp)) {
        items(state.profiles, key = { it.name }) { p ->
            ProfileRow(p, p.name == selected, onClick = { actions.pick(p); onPicked() }, onRemove = { onRemove(p.name) })
        }
    }
    Row(Modifier.fillMaxWidth().padding(vertical = NovrinSpace.S12), horizontalArrangement = Arrangement.spacedBy(NovrinSpace.S8)) {
        GhostButton(stringResource(R.string.profiles_import_file), onClick = actions.importFile)
        GhostButton(stringResource(R.string.profiles_scan), onClick = actions.scanQr)
    }
}

@Composable
private fun ProfileRow(p: ProfileSummary, selected: Boolean, onClick: () -> Unit, onRemove: () -> Unit) {
    val shape = RoundedCornerShape(NovrinRadii.Row)
    Row(
        Modifier.fillMaxWidth().clip(shape).background(if (selected) LocalStyle.current.palette.selected else Color.Transparent, shape),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            Modifier.weight(1f).heightIn(min = 56.dp).selectable(selected, role = Role.RadioButton, onClick = onClick).padding(horizontal = 10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            ProfileDisc(p.name, 40.dp)
            Spacer(Modifier.width(NovrinSpace.S12))
            Column(Modifier.weight(1f)) {
                Text(p.name, style = NovrinType.BodyStrong, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(p.host, style = NovrinType.Caption.copy(color = NovrinColors.Text2), maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            Canvas(Modifier.size(20.dp)) {
                val r = size.minDimension / 2f
                if (selected) {
                    drawCircle(NovrinColors.Ok, r - 1.dp.toPx(), style = Stroke(2.dp.toPx()))
                    drawCircle(NovrinColors.Ok, r * .45f)
                } else drawCircle(NovrinColors.DotRim, r - 1.dp.toPx(), style = Stroke(1.5.dp.toPx()))
            }
        }
        SquareButton(Glyph.Close, stringResource(R.string.profile_remove_desc, p.name), onClick = onRemove)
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
private fun ColumnScope.SettingsContent(state: VpnScreenState, actions: VpnActions, onClose: () -> Unit) {
    SheetHeader(stringResource(R.string.settings), onClose)
    Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(bottom = NovrinSpace.S16)) {
        SettingsGroup {
            SettingRow(stringResource(R.string.killswitch_heading), stringResource(R.string.killswitch_text)) {
                GhostButton(stringResource(R.string.killswitch_open), onClick = actions.openVpnSettings)
            }
            Divider()
            SettingRow(stringResource(R.string.style_heading), stringResource(R.string.style_text)) {}
            StylePicker(actions.setStyle)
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
        Modifier.padding(vertical = NovrinSpace.S24).fillMaxWidth().height(48.dp).clip(shape).background(LocalStyle.current.palette.accentBrush(), shape)
            .clickable(role = Role.Button) { actions.openVpnSettings() },
        contentAlignment = Alignment.Center,
    ) { Text(stringResource(R.string.killswitch_open), style = NovrinType.Button.copy(color = Color.White)) }
}
/** The colour style swatches: radio buttons named for TalkBack, the one in use ringed. */
@Composable
private fun StylePicker(onPick: (NovrinStyle) -> Unit) {
    val current = LocalStyle.current
    Row(
        Modifier.fillMaxWidth().selectableGroup().padding(start = 9.dp, end = 9.dp, bottom = 10.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        for (style in NovrinStyle.entries) {
            val name = stringResource(styleName(style))
            val selected = style == current
            Column(
                Modifier.clip(RoundedCornerShape(NovrinRadii.Row))
                    .selectable(selected, role = Role.RadioButton) { onPick(style) }
                    .semantics(mergeDescendants = true) { contentDescription = name }
                    .padding(6.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Box(Modifier.size(44.dp).border(2.dp, if (selected) NovrinColors.Text else Color.Transparent, CircleShape).padding(5.dp)) {
                    Box(Modifier.fillMaxSize().clip(CircleShape).background(style.palette.accentBrush(), CircleShape))
                }
                Spacer(Modifier.height(4.dp))
                Text(name, style = NovrinType.Caption.copy(color = if (selected) NovrinColors.Text else NovrinColors.Text2))
            }
        }
    }
}

internal fun styleName(style: NovrinStyle): Int = when (style) {
    NovrinStyle.Novrin -> R.string.style_novrin
    NovrinStyle.Violet -> R.string.style_violet
    NovrinStyle.Emerald -> R.string.style_emerald
    NovrinStyle.Ember -> R.string.style_ember
}
