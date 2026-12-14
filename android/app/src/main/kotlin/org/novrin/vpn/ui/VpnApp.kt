package org.novrin.vpn.ui

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.core.content.ContextCompat
import kotlinx.coroutines.delay
import org.novrin.vpn.R
import org.novrin.vpn.VpnState
import org.novrin.vpn.VpnViewModel

private const val NORD_PACKAGE = "com.nordvpn.android"

/** The VPN screens wired to the view model, Android's VPN consent and the intents they open. */
@Composable
fun VpnApp(vm: VpnViewModel) {
    val context = LocalContext.current
    val status by VpnState.status.collectAsState()
    val connectedAt by VpnState.connectedAt.collectAsState()
    val snackbar = remember { SnackbarHostState() }
    vm.message?.let { id ->
        val text = stringResource(id)
        LaunchedEffect(id, text) { snackbar.showSnackbar(text); vm.message = null }
    }
    // Android's VPN consent first; then the action that asked for it.
    var pending by remember { mutableStateOf<(() -> Unit)?>(null) }
    val consent = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { r ->
        if (r.resultCode == Activity.RESULT_OK) pending?.invoke() else vm.consentRefused()
        pending = null
    }
    val notifications = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { }
    val withConsent: (() -> Unit) -> Unit = { action ->
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) notifications.launch(Manifest.permission.POST_NOTIFICATIONS)
        val ask = VpnService.prepare(context)
        if (ask == null) action() else { pending = action; consent.launch(ask) }
    }
    val importer = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> uri?.let(vm::import) }

    // The location picked in the list this session; until then the tile shows the last one.
    var chosen by rememberSaveable { mutableStateOf<String?>(null) }
    var now by remember { mutableLongStateOf(SystemClock.elapsedRealtime()) }
    LaunchedEffect(connectedAt) {
        while (connectedAt != null) { now = SystemClock.elapsedRealtime(); delay(1000) }
    }
    val version = remember { context.packageManager.getPackageInfo(context.packageName, 0).versionName.orEmpty() }

    val state = VpnScreenState(
        status = status,
        connectedSeconds = connectedAt?.let { (now - it).coerceAtLeast(0) / 1000 },
        chosen = chosen,
        lastLocation = vm.last.location,
        reconnectLast = vm.last.reconnectLast,
        hasKey = vm.hasKey,
        nordInstalled = nordInstalled(context),
        version = version,
        list = ListState(vm.locations, vm.listFromCache, vm.listUnavailable, vm.listError, vm.refreshing),
        query = vm.query,
    )
    val actions = VpnActions(
        connect = {
            val target = connectTarget(chosen, vm.last.location, vm.locations)
            when {
                !vm.hasKey -> vm.message = R.string.locations_need_key
                target != null -> withConsent { vm.connect(target) }
                else -> withConsent { vm.quickConnect() }
            }
        },
        disconnect = { vm.disconnect() },
        // A pick while up (or on its way) switches to it; otherwise Connect uses it.
        pick = { loc ->
            chosen = loc.name
            if (status.active && vm.hasKey) withConsent { vm.connect(loc) }
        },
        setQuery = { vm.query = it },
        retry = { vm.refresh() },
        setReconnectLast = { vm.setReconnectLast(it) },
        importKey = { importer.launch(arrayOf("*/*")) },
        removeKey = { vm.removeKey() },
        openVpnSettings = { openVpnSettings(context) },
        openNord = { context.packageManager.getLaunchIntentForPackage(NORD_PACKAGE)?.let(context::startActivity) },
    )
    VpnScreen(state, actions, snackbar)
}

/** Android's own kill switch lives in its VPN settings ("Always-on VPN", "Block connections without VPN"). */
private fun openVpnSettings(context: Context) {
    try { context.startActivity(Intent(Settings.ACTION_VPN_SETTINGS)) } catch (_: ActivityNotFoundException) {
        context.startActivity(Intent(Settings.ACTION_SETTINGS))
    }
}

private fun nordInstalled(context: Context) = context.packageManager.getLaunchIntentForPackage(NORD_PACKAGE) != null
