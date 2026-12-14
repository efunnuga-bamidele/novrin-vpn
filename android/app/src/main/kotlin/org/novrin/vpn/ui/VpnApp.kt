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
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import org.novrin.vpn.R
import org.novrin.vpn.VpnState
import org.novrin.vpn.VpnViewModel
import org.novrin.vpn.core.ServerList
import org.novrin.vpn.core.VpnStatus
import org.novrin.vpn.vpn.Notices

/** Material's expanded width class starts at 840dp: locations and settings side by side from there. */
private val EXPANDED_WIDTH = 840.dp
private const val NORD_PACKAGE = "com.nordvpn.android"

@Composable
fun VpnApp(vm: VpnViewModel) {
    val context = LocalContext.current
    val status by VpnState.status.collectAsState()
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

    Scaffold(snackbarHost = { SnackbarHost(snackbar) }) { padding ->
        BoxWithConstraints(Modifier.fillMaxSize().padding(padding)) {
            val pad = PaddingValues(16.dp)
            val status_: LazyListScope.() -> Unit = { item { StatusCard(vm, status, withConsent) } }
            val settings: LazyListScope.() -> Unit = {
                item { KeyCard(vm) { importer.launch(arrayOf("*/*")) } }
                item { ReconnectCard(vm) }
                item { KillSwitchCard(context) }
                if (nordInstalled(context)) item { NordCard(context) }
                item { AboutCard(context) }
            }
            val list: LazyListScope.() -> Unit = { locationItems(vm, status, withConsent) }
            val spaced = Arrangement.spacedBy(12.dp)
            if (maxWidth >= EXPANDED_WIDTH) {
                Row(Modifier.fillMaxSize()) {
                    LazyColumn(Modifier.weight(0.5f).fillMaxHeight(), contentPadding = pad, verticalArrangement = spaced) { status_(); list() }
                    VerticalDivider()
                    LazyColumn(Modifier.weight(0.5f).fillMaxHeight(), contentPadding = pad, verticalArrangement = spaced) { settings() }
                }
            } else {
                LazyColumn(Modifier.fillMaxSize(), contentPadding = pad, verticalArrangement = spaced) { status_(); settings(); list() }
            }
        }
    }
}

@Composable
private fun Section(title: String, content: @Composable () -> Unit) {
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(title, style = MaterialTheme.typography.titleMedium)
            content()
        }
    }
}

@Composable
private fun StatusCard(vm: VpnViewModel, status: VpnStatus, withConsent: (() -> Unit) -> Unit) {
    Section(stringResource(R.string.status_heading)) {
        Text(
            when (status) {
                is VpnStatus.Connected -> stringResource(R.string.status_connected, status.location)
                is VpnStatus.Connecting -> stringResource(R.string.status_connecting, status.location)
                is VpnStatus.Failed -> stringResource(Notices.failureText(status.failure))
                VpnStatus.Down -> stringResource(R.string.status_disconnected)
            },
            style = MaterialTheme.typography.bodyLarge,
        )
        vm.last.location?.let { Text(stringResource(R.string.status_last, it), style = MaterialTheme.typography.bodyMedium) }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (status.active) {
                Button(onClick = { vm.disconnect() }) { Text(stringResource(R.string.disconnect)) }
            } else {
                Button(onClick = { withConsent { vm.quickConnect() } }, enabled = vm.hasKey) { Text(stringResource(R.string.quick_connect)) }
            }
        }
    }
}

private fun LazyListScope.locationItems(vm: VpnViewModel, status: VpnStatus, withConsent: (() -> Unit) -> Unit) {
    item {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(R.string.locations_heading), style = MaterialTheme.typography.titleMedium, modifier = Modifier.weight(1f))
                TextButton(onClick = { vm.refresh() }, enabled = !vm.refreshing) { Text(stringResource(R.string.locations_refresh)) }
            }
            OutlinedTextField(vm.query, { vm.query = it }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.locations_search)) }, singleLine = true)
            when {
                vm.locations == null && vm.listUnavailable -> {
                    val (text, arg) = listFailureText(vm.listError)
                    Text(if (arg == null) stringResource(text) else stringResource(text, arg))
                }
                vm.locations == null -> Text(stringResource(R.string.locations_loading))
                vm.listFromCache && vm.listUnavailable -> Text(stringResource(R.string.locations_cached))
            }
            if (!vm.hasKey) Text(stringResource(R.string.locations_need_key))
        }
    }
    val shown = ServerList.search(vm.locations.orEmpty(), vm.query)
    if (vm.locations != null && shown.isEmpty()) item { Text(stringResource(R.string.locations_none_match)) }
    items(shown, key = { it.name }) { loc ->
        val current = (status as? VpnStatus.Connected)?.location == loc.name
        ListItem(
            headlineContent = { Text(loc.name) },
            supportingContent = if (current) { { Text(stringResource(R.string.status_connected, loc.name)) } } else null,
            modifier = Modifier.clickable(enabled = vm.hasKey && !current) { withConsent { vm.connect(loc) } },
        )
    }
}

@Composable
private fun KeyCard(vm: VpnViewModel, onImport: () -> Unit) {
    var confirm by rememberSaveable { mutableStateOf(false) }
    Section(stringResource(R.string.key_heading)) {
        Text(stringResource(if (vm.hasKey) R.string.key_saved else R.string.key_none))
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedButton(onClick = onImport) { Text(stringResource(if (vm.hasKey) R.string.key_replace else R.string.key_import)) }
            if (vm.hasKey) TextButton(onClick = { confirm = true }) { Text(stringResource(R.string.key_remove)) }
        }
    }
    if (confirm) {
        AlertDialog(
            onDismissRequest = { confirm = false },
            title = { Text(stringResource(R.string.key_remove_title)) },
            text = { Text(stringResource(R.string.key_remove_text)) },
            confirmButton = { TextButton(onClick = { confirm = false; vm.removeKey() }) { Text(stringResource(R.string.remove)) } },
            dismissButton = { TextButton(onClick = { confirm = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

@Composable
private fun ReconnectCard(vm: VpnViewModel) {
    Card(Modifier.fillMaxWidth()) {
        Row(Modifier.padding(16.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(stringResource(R.string.reconnect_last), style = MaterialTheme.typography.titleMedium)
                Text(stringResource(R.string.reconnect_last_text), style = MaterialTheme.typography.bodyMedium)
            }
            Switch(vm.last.reconnectLast, { vm.setReconnectLast(it) })
        }
    }
}

@Composable
private fun KillSwitchCard(context: Context) {
    Section(stringResource(R.string.killswitch_heading)) {
        Text(stringResource(R.string.killswitch_text))
        OutlinedButton(onClick = {
            try { context.startActivity(Intent(Settings.ACTION_VPN_SETTINGS)) } catch (_: ActivityNotFoundException) {
                context.startActivity(Intent(Settings.ACTION_SETTINGS))
            }
        }) { Text(stringResource(R.string.killswitch_open)) }
    }
}

private fun nordInstalled(context: Context) = context.packageManager.getLaunchIntentForPackage(NORD_PACKAGE) != null

@Composable
private fun NordCard(context: Context) {
    Section(stringResource(R.string.nord_heading)) {
        Text(stringResource(R.string.nord_text))
        OutlinedButton(onClick = { context.packageManager.getLaunchIntentForPackage(NORD_PACKAGE)?.let(context::startActivity) }) {
            Text(stringResource(R.string.nord_open))
        }
    }
}

@Composable
private fun AboutCard(context: Context) {
    Section(stringResource(R.string.about_heading)) {
        Text(stringResource(R.string.about_text))
        val version = context.packageManager.getPackageInfo(context.packageName, 0).versionName.orEmpty()
        Text(stringResource(R.string.about_version, version), style = MaterialTheme.typography.bodySmall)
    }
}
