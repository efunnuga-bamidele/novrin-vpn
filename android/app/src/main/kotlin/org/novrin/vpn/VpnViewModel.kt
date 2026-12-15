package org.novrin.vpn

import android.app.Application
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.novrin.vpn.core.ConfResult
import org.novrin.vpn.core.LastLocation
import org.novrin.vpn.core.LastLocationState
import org.novrin.vpn.core.Location
import org.novrin.vpn.core.ServiceControl
import org.novrin.vpn.core.VpnStatus
import org.novrin.vpn.core.SurfsharkConf
import org.novrin.vpn.data.ServerListResult
import org.novrin.vpn.data.ServerRepository
import org.novrin.vpn.ui.confProblemText
import org.novrin.vpn.vpn.Notices
import org.novrin.vpn.vpn.NovrinVpnService

/** The app's state across configuration changes; all file and network work runs off the main thread. */
class VpnViewModel(app: Application) : AndroidViewModel(app) {
    private val ctx get() = getApplication<Application>()

    var locations by mutableStateOf<List<Location>?>(null)
        private set
    var listFromCache by mutableStateOf(false)
        private set
    var listUnavailable by mutableStateOf(false)
        private set
    /** What failed the last time the list could not be loaded (null: the answer was not a list). */
    var listError by mutableStateOf<IOException?>(null)
        private set
    var refreshing by mutableStateOf(false)
        private set
    var hasKey by mutableStateOf(false)
        private set
    var last by mutableStateOf(LastLocationState())
        private set
    var query by mutableStateOf("")
    /** A one-off message (string resource) for the snackbar. */
    var message by mutableStateOf<Int?>(null)

    init {
        viewModelScope.launch {
            withContext(Dispatchers.IO) {
                hasKey = Stores.vault(ctx).hasKey()
                last = Stores.lastLocation(ctx).load()
            }
            load { it.load() }
        }
        // The service records the last location when a connect succeeds: read it back then.
        viewModelScope.launch {
            VpnState.status.collect { s ->
                if (s is VpnStatus.Connected) last = withContext(Dispatchers.IO) { Stores.lastLocation(ctx).load() }
            }
        }
    }

    fun refresh() = viewModelScope.launch { load { it.refresh() } }

    private suspend fun load(how: (ServerRepository) -> ServerListResult) {
        if (refreshing) return
        refreshing = true
        try {
            when (val r = withContext(Dispatchers.IO) { how(Stores.servers(ctx)) }) {
                is ServerListResult.Ok -> { locations = r.locations; listFromCache = r.fromCache; listUnavailable = false }
                is ServerListResult.Unavailable -> { listUnavailable = true; listError = r.error }
            }
        } finally {
            refreshing = false
        }
    }

    /** Reads at most one byte past the limit, so a larger file is rejected without reading it all. */
    fun import(uri: Uri) = viewModelScope.launch {
        message = withContext(Dispatchers.IO) {
            val bytes = try {
                ctx.contentResolver.openInputStream(uri)?.use { it.readNBytesCompat(SurfsharkConf.MAX_BYTES + 1) }
            } catch (_: IOException) { null } catch (_: SecurityException) { null }
            when (val r = bytes?.let { SurfsharkConf.parse(String(it, Charsets.UTF_8)) }) {
                null -> R.string.import_unreadable
                is ConfResult.Rejected -> confProblemText(r.problem)
                is ConfResult.Imported -> if (Stores.vault(ctx).save(r.key)) { hasKey = true; R.string.key_imported } else R.string.import_failed
            }
        }
    }

    fun removeKey() = viewModelScope.launch {
        NovrinVpnService.start(ctx, ServiceControl.ACTION_DISCONNECT)
        withContext(Dispatchers.IO) { Stores.vault(ctx).remove() }
        hasKey = false
        message = R.string.key_removed
    }

    fun setReconnectLast(on: Boolean) = viewModelScope.launch {
        last = last.copy(reconnectLast = on)
        val state = last
        withContext(Dispatchers.IO) { Stores.lastLocation(ctx).run { save(load().copy(reconnectLast = state.reconnectLast)) } }
    }

    fun connect(location: Location) {
        NovrinVpnService.start(ctx, ServiceControl.ACTION_CONNECT, location.name)
    }

    fun disconnect() = NovrinVpnService.start(ctx, ServiceControl.ACTION_DISCONNECT)

    /** Quick Connect in the app: the last location, or a message saying what is missing (the app is already open). */
    fun quickConnect() {
        val q = LastLocation.quickConnect(last, hasKey, locations.orEmpty())
        val (loc, failure) = ServiceControl.target(q)
        if (loc != null) connect(loc) else message = Notices.failureText(failure!!)
    }

    fun consentRefused() { message = R.string.consent_refused }
}

private fun java.io.InputStream.readNBytesCompat(n: Int): ByteArray {
    val out = java.io.ByteArrayOutputStream()
    val buf = ByteArray(8192)
    while (out.size() < n) {
        val r = read(buf, 0, minOf(buf.size, n - out.size()))
        if (r < 0) break
        out.write(buf, 0, r)
    }
    return out.toByteArray()
}
