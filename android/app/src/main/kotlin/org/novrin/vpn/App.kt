package org.novrin.vpn

import android.content.Context
import android.net.VpnService
import android.os.SystemClock
import java.io.File
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.novrin.vpn.core.VpnStatus
import org.novrin.vpn.data.AndroidKeystoreKey
import org.novrin.vpn.data.LastProfileStore
import org.novrin.vpn.data.Migration
import org.novrin.vpn.data.ProfileVault
import org.novrin.vpn.data.StyleStore
import org.novrin.vpn.ui.connectedAtAfter

/**
 * The app's stores, one place for their files. All of them do blocking I/O: call off the main
 * thread. The first store asked for in a process runs the 1.x [Migration] first, whoever asks
 * (the app, the tile, or Android's always-on start of the service).
 */
object Stores {
    @Volatile private var migrated = false

    private fun migrate(c: Context) {
        if (migrated) return
        synchronized(this) {
            if (migrated) return
            Migration(c.noBackupFilesDir, c.cacheDir) { AndroidKeystoreKey(Migration.OLD_KEY_ALIAS).delete() }.run()
            migrated = true
        }
    }

    fun profiles(c: Context): ProfileVault {
        migrate(c)
        return ProfileVault(File(c.noBackupFilesDir, ProfileVault.FILE), AndroidKeystoreKey(ProfileVault.KEY_ALIAS))
    }

    fun lastProfile(c: Context): LastProfileStore {
        migrate(c)
        return LastProfileStore(File(c.noBackupFilesDir, LastProfileStore.FILE))
    }

    fun style(c: Context) = StyleStore(File(c.noBackupFilesDir, StyleStore.FILE))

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
