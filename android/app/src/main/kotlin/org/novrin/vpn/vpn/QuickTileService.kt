package org.novrin.vpn.vpn

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import androidx.core.service.quicksettings.PendingIntentActivityWrapper
import androidx.core.service.quicksettings.TileServiceCompat
import org.novrin.vpn.MainActivity
import org.novrin.vpn.R
import org.novrin.vpn.Stores
import org.novrin.vpn.VpnState
import org.novrin.vpn.core.LastLocation
import org.novrin.vpn.core.ServiceControl
import org.novrin.vpn.core.TileAction
import org.novrin.vpn.core.TileDecision
import org.novrin.vpn.core.VpnStatus
import org.novrin.vpn.data.ServerListResult

/** The Quick Settings tile: on while connected; a tap quick-connects or disconnects, or opens the app. */
class QuickTileService : TileService() {
    override fun onStartListening() = show()

    private fun show() {
        val tile = qsTile ?: return
        val s = VpnState.status.value
        tile.state = if (s.active) Tile.STATE_ACTIVE else Tile.STATE_INACTIVE
        tile.subtitle = when (s) {
            is VpnStatus.Connected -> s.location
            is VpnStatus.Connecting -> getString(R.string.status_connecting_short)
            else -> getString(R.string.status_disconnected)
        }
        tile.updateTile()
    }

    override fun onClick() {
        val status = VpnState.status.value
        val consent = Stores.hasConsent(this)
        // Quick Connect reads files and maybe the network: not on the main thread.
        Thread {
            val action = TileDecision.onTap(status, consent) {
                val locations = (Stores.servers(this).load() as? ServerListResult.Ok)?.locations.orEmpty()
                LastLocation.quickConnect(Stores.lastLocation(this).load(), Stores.vault(this).hasKey(), locations)
            }
            Handler(Looper.getMainLooper()).post {
                when (action) {
                    TileAction.DISCONNECT -> NovrinVpnService.start(this, ServiceControl.ACTION_DISCONNECT)
                    TileAction.CONNECT -> NovrinVpnService.start(this, ServiceControl.ACTION_QUICK)
                    TileAction.OPEN_APP -> openApp()
                }
            }
        }.start()
    }

    // API 34 made the Intent overload throw for apps targeting 34+; TileServiceCompat uses the
    // PendingIntent overload there and the Intent one below.
    private fun openApp() {
        val intent = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        TileServiceCompat.startActivityAndCollapse(this, PendingIntentActivityWrapper(this, 0, intent, 0, false))
    }

    companion object {
        fun refresh(c: Context) = requestListeningState(c, ComponentName(c, QuickTileService::class.java))
    }
}
