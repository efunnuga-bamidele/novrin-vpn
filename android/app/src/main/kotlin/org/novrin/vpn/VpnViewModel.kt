package org.novrin.vpn

import android.app.Application
import android.net.Uri
import android.provider.OpenableColumns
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
import org.novrin.vpn.core.Failure
import org.novrin.vpn.core.LastProfile
import org.novrin.vpn.core.LastProfileState
import org.novrin.vpn.core.ProfileSummary
import org.novrin.vpn.core.ServiceControl
import org.novrin.vpn.core.VpnStatus
import org.novrin.vpn.core.WgConf
import org.novrin.vpn.data.RemoveResult
import org.novrin.vpn.ui.UiMessage
import org.novrin.vpn.ui.importMessage
import org.novrin.vpn.ui.inUse
import org.novrin.vpn.ui.look.NovrinStyle
import org.novrin.vpn.ui.parseQr
import org.novrin.vpn.vpn.Notices
import org.novrin.vpn.vpn.NovrinVpnService

/** The app's state across configuration changes; all file and Keystore work runs off the main thread. */
class VpnViewModel(app: Application) : AndroidViewModel(app) {
    private val ctx get() = getApplication<Application>()

    /** The imported server profiles, in import order: names and servers only, no key. */
    var profiles by mutableStateOf<List<ProfileSummary>>(emptyList())
        private set
    /** The stored profiles are there but cannot be opened now (the Keystore failing): not the same as none. */
    var unreadable by mutableStateOf(false)
        private set
    /** "Reconnect to my last profile" and the profile last connected. */
    var last by mutableStateOf(LastProfileState())
        private set
    /** The colour style. */
    var style by mutableStateOf(NovrinStyle.Novrin)
        private set
    /** A one-off message (string resource) for the snackbar. */
    var message by mutableStateOf<UiMessage?>(null)

    init {
        viewModelScope.launch { reload() }
        // The service records the last profile when a connect succeeds: read it back then.
        viewModelScope.launch {
            VpnState.status.collect { s ->
                if (s is VpnStatus.Connected) last = withContext(Dispatchers.IO) { Stores.lastProfile(ctx).load() }
            }
        }
    }

    private suspend fun reload() {
        val (p, l) = withContext(Dispatchers.IO) { Stores.profiles(ctx).list() to Stores.lastProfile(ctx).load() }
        profiles = p.orEmpty().map { it.summary() }
        unreadable = p == null
        last = l
        style = withContext(Dispatchers.IO) { Stores.style(ctx).load() }
    }

    private suspend fun store(parse: () -> ConfResult) {
        message = withContext(Dispatchers.IO) { importMessage(parse()) { Stores.profiles(ctx).add(it) } }
        reload()
    }

    /** A profile from wg-quick [text], named [name]. */
    fun importText(name: String, text: String) = viewModelScope.launch { store { WgConf.parse(name, text) } }

    /** A profile from a scanned QR code's text. */
    fun importQr(text: String) = viewModelScope.launch { store { parseQr(text) } }

    /** A .conf file; named after the file. Reads at most one byte past the limit, so a larger file is rejected without reading it all. */
    fun importFile(uri: Uri) = viewModelScope.launch {
        val read = withContext(Dispatchers.IO) {
            try {
                val name = ctx.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                    ?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
                ctx.contentResolver.openInputStream(uri)?.use { it.readNBytesCompat(WgConf.MAX_BYTES + 1) }
                    ?.let { WgConf.nameFrom(name) to WgConf.decode(it) }
            } catch (_: IOException) { null } catch (_: SecurityException) { null }
        }
        if (read == null) message = UiMessage(R.string.import_unreadable) else store { WgConf.parse(read.first, read.second) }
    }

    /** Removes the profile named [name]; the VPN goes down first when it is up (or on its way) on it. */
    fun remove(name: String) = viewModelScope.launch {
        if (inUse(VpnState.status.value) == name) disconnect()
        val removed = withContext(Dispatchers.IO) { Stores.profiles(ctx).remove(name) }
        reload()
        message = UiMessage(when (removed) {
            RemoveResult.REMOVED -> R.string.profile_removed
            RemoveResult.FAILED -> R.string.remove_failed
            RemoveResult.UNREADABLE -> R.string.profiles_unreadable
        })
    }

    fun setStyle(s: NovrinStyle) = viewModelScope.launch {
        style = s
        withContext(Dispatchers.IO) { Stores.style(ctx).save(s) }
    }

    fun setReconnectLast(on: Boolean) = viewModelScope.launch {
        last = last.copy(reconnectLast = on)
        withContext(Dispatchers.IO) { Stores.lastProfile(ctx).run { save(load().copy(reconnectLast = on)) } }
    }

    fun connect(name: String) = NovrinVpnService.start(ctx, ServiceControl.ACTION_CONNECT, name)

    fun disconnect() = NovrinVpnService.start(ctx, ServiceControl.ACTION_DISCONNECT)

    /** Quick Connect in the app: the last profile (or the first), or a message saying what is missing. */
    fun quickConnect() {
        val name = LastProfile.pick(last, profiles.map { it.name })
        if (name != null) connect(name) else message = UiMessage(if (unreadable) R.string.profiles_unreadable else Notices.failureText(Failure.NO_PROFILE))
    }

    fun consentRefused() { message = UiMessage(R.string.consent_refused) }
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
