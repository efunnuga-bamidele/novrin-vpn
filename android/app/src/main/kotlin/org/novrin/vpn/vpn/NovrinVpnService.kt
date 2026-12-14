package org.novrin.vpn.vpn

import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import androidx.core.app.ServiceCompat
import com.wireguard.android.backend.GoBackend
import com.wireguard.android.backend.Tunnel
import com.wireguard.config.Config
import java.util.concurrent.Executors
import org.novrin.vpn.R
import org.novrin.vpn.Stores
import org.novrin.vpn.VpnState
import org.novrin.vpn.core.Failure
import org.novrin.vpn.core.LastLocation
import org.novrin.vpn.core.Location
import org.novrin.vpn.core.ServiceCommand
import org.novrin.vpn.core.ServiceControl
import org.novrin.vpn.core.TunnelConfig
import org.novrin.vpn.core.VpnStatus
import org.novrin.vpn.data.ServerListResult

/**
 * The app's VpnService. It extends the WireGuard library's GoBackend.VpnService (whose own manifest
 * entry the app's manifest removes), so this is the one service Android starts for always-on VPN,
 * and GoBackend builds the tunnel on this instance: its onCreate hands GoBackend the running
 * service, and every setState below runs while the service is up. The config text holds the
 * private key: it goes only to Config.parse.
 */
class NovrinVpnService : GoBackend.VpnService() {
    private val worker = Executors.newSingleThreadExecutor()
    private lateinit var backend: GoBackend
    private val tunnel = object : Tunnel {
        override fun getName() = "novrin"
        override fun onStateChange(newState: Tunnel.State) {
            if (newState == Tunnel.State.DOWN && VpnState.status.value is VpnStatus.Connected) VpnState.set(this@NovrinVpnService, VpnStatus.Down)
        }
    }

    override fun onCreate() {
        super.onCreate()
        backend = GoBackend(applicationContext)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        super.onStartCommand(intent, flags, startId)
        when (val cmd = ServiceControl.command(intent?.action, intent?.getStringExtra(EXTRA_LOCATION))) {
            ServiceCommand.Disconnect -> worker.execute { down(); stop() }
            else -> {
                // Started with startForegroundService (tile, app): be in the foreground at once.
                foreground(getString(R.string.status_connecting_short))
                worker.execute { connect(cmd) }
            }
        }
        return START_NOT_STICKY
    }

    private fun foreground(text: String) = ServiceCompat.startForeground(
        this, Notices.STATUS_ID, Notices.status(this, text), ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
    )

    private fun connect(cmd: ServiceCommand) {
        val repo = Stores.servers(this)
        val locations = (repo.load() as? ServerListResult.Ok)?.locations.orEmpty()
        val store = Stores.lastLocation(this)
        val vault = Stores.vault(this)
        val location: Location? = when (cmd) {
            is ServiceCommand.Connect -> locations.firstOrNull { it.name == cmd.location } ?: return fail(Failure.NOT_LISTED, system = false)
            else -> {
                val (loc, failure) = ServiceControl.target(LastLocation.quickConnect(store.load(), vault.hasKey(), locations))
                if (failure != null) return fail(failure, system = true)
                loc
            }
        }
        val key = vault.load() ?: return fail(Failure.NO_KEY, system = cmd !is ServiceCommand.Connect)
        location!!
        VpnState.set(this, VpnStatus.Connecting(location.name))
        foreground(getString(R.string.status_connecting, location.name))
        val address = Endpoint.resolve(this, location.host) ?: return fail(Failure.NO_NETWORK, system = false)
        try {
            val config = Config.parse(TunnelConfig.build(key, location, address).byteInputStream())
            if (backend.getState(tunnel) == Tunnel.State.UP) backend.setState(tunnel, Tunnel.State.DOWN, null)
            backend.setState(tunnel, Tunnel.State.UP, config)
        } catch (_: Exception) {
            return fail(Failure.TUNNEL, system = false)
        }
        store.save(store.load().remember(location))
        VpnState.set(this, VpnStatus.Connected(location.name))
        foreground(getString(R.string.status_connected, location.name))
    }

    /** Stays down. A start the user did not ask for in the app (always-on, tile) also posts the "open the app" notice. */
    private fun fail(failure: Failure, system: Boolean) {
        down()
        VpnState.set(this, VpnStatus.Failed(failure))
        if (system) Notices.cannotConnect(this, failure)
        stop()
    }

    private fun down() {
        try { backend.setState(tunnel, Tunnel.State.DOWN, null) } catch (_: Exception) { /* already down */ }
        VpnState.set(this, VpnStatus.Down)
    }

    private fun stop() {
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onRevoke() {
        worker.execute { down(); stop() }
    }

    override fun onDestroy() {
        worker.shutdown()
        super.onDestroy()
        if (VpnState.status.value.active) VpnState.set(this, VpnStatus.Down)
    }

    companion object {
        const val EXTRA_LOCATION = "org.novrin.vpn.extra.LOCATION"

        fun start(c: Context, action: String, location: String? = null) {
            val i = Intent(c, NovrinVpnService::class.java).setAction(action)
            if (location != null) i.putExtra(EXTRA_LOCATION, location)
            if (action == ServiceControl.ACTION_DISCONNECT) c.startService(i) else c.startForegroundService(i)
        }
    }
}
