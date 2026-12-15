package org.novrin.vpn

import android.content.Context
import android.net.VpnService
import android.os.SystemClock
import java.io.File
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.novrin.vpn.core.VpnStatus
import org.novrin.vpn.data.AndroidKeystoreKey
import org.novrin.vpn.data.KeyVault
import org.novrin.vpn.data.LastLocationStore
import org.novrin.vpn.data.ServerRepository
import org.novrin.vpn.ui.connectedAtAfter

/** The app's stores, one place for their files. All of them do blocking I/O: call off the main thread. */
object Stores {
    fun vault(c: Context) = KeyVault(File(c.noBackupFilesDir, "surfshark-key.bin"), AndroidKeystoreKey())
    fun lastLocation(c: Context) = LastLocationStore(File(c.noBackupFilesDir, "last-location.conf"))
    fun servers(c: Context) = ServerRepository(File(c.cacheDir, "surfshark-servers.json"))

    /** Android's VPN consent (VpnService.prepare) has been given to this app. */
    fun hasConsent(c: Context) = VpnService.prepare(c) == null
}

/** The VPN's state in this process; the tunnel lives and dies with the process, so Down is the right start. */
object VpnState {
    private val state = MutableStateFlow<VpnStatus>(VpnStatus.Down)
    val status: StateFlow<VpnStatus> = state
    private val since = MutableStateFlow<Long?>(null)
    /** When the tunnel came up (SystemClock.elapsedRealtime), while connected: the app's "connected for". */
    val connectedAt: StateFlow<Long?> = since

    fun set(context: Context, status: VpnStatus) {
        since.value = connectedAtAfter(state.value, status, since.value, SystemClock.elapsedRealtime())
        state.value = status
        org.novrin.vpn.vpn.QuickTileService.refresh(context)
    }
}
