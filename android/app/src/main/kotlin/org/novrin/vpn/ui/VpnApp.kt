package org.novrin.vpn.ui

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.core.content.ContextCompat
import com.journeyapps.barcodescanner.ScanContract
import com.journeyapps.barcodescanner.ScanOptions
import org.novrin.vpn.R
import org.novrin.vpn.VpnState
import org.novrin.vpn.VpnViewModel

/** The VPN screens wired to the view model, Android's VPN consent and the intents they open. */
@Composable
fun VpnApp(vm: VpnViewModel) {
    val context = LocalContext.current
    val status by VpnState.status.collectAsState()
    val connectedAt by VpnState.connectedAt.collectAsState()
    val snackbar = remember { SnackbarHostState() }
    vm.message?.let { m ->
        val text = m.arg?.let { stringResource(m.id, it) } ?: stringResource(m.id)
        LaunchedEffect(m, text) { snackbar.showSnackbar(text); vm.message = null }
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
    val importer = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri -> uri?.let(vm::importFile) }
    val scanner = rememberLauncherForActivityResult(ScanContract()) { r -> r.contents?.let(vm::importQr) }
    val prompt = stringResource(R.string.scan_prompt)
    val scan = {
        scanner.launch(ScanOptions().setDesiredBarcodeFormats(ScanOptions.QR_CODE).setPrompt(prompt).setBeepEnabled(false).setOrientationLocked(false))
    }
    // The camera is asked for only here, when the user taps Scan QR code.
    val camera = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) scan() else vm.message = UiMessage(R.string.camera_refused)
    }

    // The profile picked in the list this session; until then Home shows Quick Connect's.
    var chosen by rememberSaveable { mutableStateOf<String?>(null) }
    val version = remember { context.packageManager.getPackageInfo(context.packageName, 0).versionName.orEmpty() }

    val state = VpnScreenState(
        status = status,
        connectedAt = connectedAt,
        profiles = vm.profiles,
        chosen = chosen,
        lastProfile = vm.last.profile,
        reconnectLast = vm.last.reconnectLast,
        version = version,
        profilesUnreadable = vm.unreadable,
    )
    val actions = VpnActions(
        connect = {
            val target = chosen?.takeIf { n -> vm.profiles.any { it.name == n } }
            when {
                vm.profiles.isEmpty() -> vm.message = UiMessage(if (vm.unreadable) R.string.profiles_unreadable else R.string.failure_no_profile)
                target != null -> withConsent { vm.connect(target) }
                else -> withConsent { vm.quickConnect() }
            }
        },
        disconnect = { vm.disconnect() },
        // A pick while up (or on its way) on another profile switches to it; otherwise Connect uses it.
        pick = { p ->
            chosen = p.name
            if (status.active && inUse(status) != p.name) withConsent { vm.connect(p.name) }
        },
        setReconnectLast = { vm.setReconnectLast(it) },
        importFile = { importer.launch(arrayOf("*/*")) },
        scanQr = {
            if (ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) scan()
            else camera.launch(Manifest.permission.CAMERA)
        },
        remove = { vm.remove(it) },
        openVpnSettings = { openVpnSettings(context) },
        setStyle = { vm.setStyle(it) },
    )
    VpnScreen(state, actions, snackbar)
}

/** Android's own kill switch lives in its VPN settings ("Always-on VPN", "Block connections without VPN"). */
private fun openVpnSettings(context: Context) {
    try { context.startActivity(Intent(Settings.ACTION_VPN_SETTINGS)) } catch (_: ActivityNotFoundException) {
        context.startActivity(Intent(Settings.ACTION_SETTINGS))
    }
}

