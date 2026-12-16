package org.novrin.vpn.vpn

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.ServiceInfo
import android.os.IBinder
import androidx.core.app.ServiceCompat
import com.wireguard.android.backend.GoBackend
import com.wireguard.android.backend.Tunnel
import com.wireguard.config.Config
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ScheduledThreadPoolExecutor
import java.util.concurrent.TimeUnit
import org.novrin.vpn.R
import org.novrin.vpn.Stores
import org.novrin.vpn.VpnState
import org.novrin.vpn.core.Failure
import org.novrin.vpn.core.LastProfile
import org.novrin.vpn.core.Profile
import org.novrin.vpn.core.ServiceCommand
import org.novrin.vpn.core.ServiceControl
import org.novrin.vpn.core.TunnelConfig
import org.novrin.vpn.core.VpnStatus
import org.novrin.vpn.core.Watchdog

/**
 * The app's VpnService. It extends the WireGuard library's GoBackend.VpnService (whose own manifest
 * entry the app's manifest removes), so this is the one service Android starts for always-on VPN,
 * and GoBackend builds the tunnel on this instance: its onCreate hands GoBackend the running
 * service, and every setState below runs while the service is up. The config text holds the
 * private key: it goes only to Config.parse.
 *
 * While the tunnel is up a [Watchdog] check runs on the worker (no wake lock: it sleeps with the
 * phone): Connected once the server answers, and a fresh lookup of the server's name when it
 * stops answering, in case its address changed.
 */
class NovrinVpnService : GoBackend.VpnService() {
    /** Every connect, disconnect and watchdog check runs here, one at a time. */
    private val worker = ScheduledThreadPoolExecutor(1).apply { executeExistingDelayedTasksAfterShutdownPolicy = false }
    /** The tunnel the watchdog looks after; null while down. Used on [worker] only. */
    private var watched: Watched? = null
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
        when (val cmd = ServiceControl.command(intent?.action, intent?.getStringExtra(EXTRA_PROFILE))) {
            ServiceCommand.Disconnect -> worker.execute { down(); stop() }
            ServiceCommand.Stay -> Unit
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
        val profiles = Stores.profiles(this).list()
        val store = Stores.lastProfile(this)
        val (profile, failure) = when (cmd) {
            is ServiceCommand.Connect -> ServiceControl.target(cmd.profileName, profiles)
            else -> ServiceControl.target(LastProfile.quickConnect(store.load(), profiles))
        }
        if (profile == null) return fail(failure ?: Failure.NO_PROFILE, cmd)
        watched = null
        VpnState.set(this, VpnStatus.Connecting(profile.name))
        foreground(getString(R.string.status_connecting, profile.name))
        val address = Endpoint.resolve(this, profile.endpointHost, ServiceControl.networkWaitSeconds(cmd)) ?: return fail(Failure.NO_NETWORK, cmd)
        val now = System.currentTimeMillis()
        try {
            bringUp(config(profile, address))
        } catch (_: Exception) {
            return fail(Failure.TUNNEL, cmd)
        }
        store.save(store.load().remember(profile))
        val w = Watched(profile, cmd, address, resolvedMs = now, upMs = now)
        watched = w
        check(w)
    }

    private fun config(profile: Profile, address: String) = Config.parse(TunnelConfig.build(profile, address).byteInputStream())

    private class Watched(val profile: Profile, val cmd: ServiceCommand, var address: String, var resolvedMs: Long, var upMs: Long)

    /**
     * One watchdog check of [w], on [worker]: the status from the latest handshake, a fresh lookup
     * (on a network that is not a VPN, so never through the tunnel) when the server has gone
     * quiet, the new address put in when it changed; then the next check. Stops once [w] is no
     * longer the tunnel up (disconnect, switch, failure).
     */
    private fun check(w: Watched) {
        if (watched !== w) return
        val now = System.currentTimeMillis()
        var handshake = latestHandshake()
        show(Watchdog.status(w.profile.name, handshake))
        if (Watchdog.shouldResolve(now, handshake, w.resolvedMs)) {
            val fresh = Endpoint.resolve(this, w.profile.endpointHost, ServiceControl.NETWORK_WAIT_SECONDS)
            w.resolvedMs = System.currentTimeMillis()
            if (fresh != null && Watchdog.shouldReapply(w.address, fresh)) {
                // Connecting before the switch, so the tunnel's DOWN on the way is not read as a disconnect.
                show(VpnStatus.Connecting(w.profile.name))
                try {
                    bringUp(config(w.profile, fresh))
                } catch (_: Exception) {
                    return fail(Failure.TUNNEL, w.cmd)
                }
                w.address = fresh
                w.upMs = System.currentTimeMillis()
                handshake = 0L
            }
        }
        val next = Watchdog.nextCheckMs(System.currentTimeMillis() - w.upMs, handshake)
        try {
            worker.schedule({ check(w) }, next, TimeUnit.MILLISECONDS)
        } catch (_: RejectedExecutionException) { /* the service is going away */ }
    }

    /** The peer's latest handshake (epoch ms), 0 for none yet. */
    private fun latestHandshake(): Long = try {
        val stats = backend.getStatistics(tunnel)
        stats.peers().maxOfOrNull { stats.peer(it)?.latestHandshakeEpochMillis() ?: 0L } ?: 0L
    } catch (_: Exception) {
        0L
    }

    /** [status] to the app, the tile and the notification, when it changed. */
    private fun show(status: VpnStatus) {
        if (VpnState.status.value == status) return
        VpnState.set(this, status)
        when (status) {
            is VpnStatus.Connecting -> foreground(getString(R.string.status_connecting, status.profile))
            is VpnStatus.Connected -> foreground(getString(R.string.status_connected, status.profile))
            else -> Unit
        }
    }

    /**
     * A switch (the tunnel is up) goes DOWN then UP. GoBackend's DOWN calls stopSelf() on this
     * service, and Android drops its own binding once the old interface is gone: with neither
     * left before the new establish() binds, Android destroys the service, and
     * GoBackend.VpnService.onDestroy turns the new tunnel off. Our own binding, taken before DOWN
     * and let go after UP, keeps the service alive across that gap whatever the timing; the
     * Stay start after DOWN makes it a started service again, as after a first connect.
     */
    private fun bringUp(config: Config) {
        if (backend.getState(tunnel) != Tunnel.State.UP) {
            backend.setState(tunnel, Tunnel.State.UP, config)
            return
        }
        bindService(Intent(this, NovrinVpnService::class.java), hold, BIND_AUTO_CREATE)
        try {
            backend.setState(tunnel, Tunnel.State.DOWN, null)
            startService(Intent(this, NovrinVpnService::class.java).setAction(ServiceControl.ACTION_STAY))
            backend.setState(tunnel, Tunnel.State.UP, config)
        } finally {
            unbindService(hold)
        }
    }

    /** A binding that only keeps the service up (VpnService binds nothing but Android's own action). */
    private val hold = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, service: IBinder?) = Unit
        override fun onServiceDisconnected(name: ComponentName?) = Unit
    }

    /** Stays down. A start the user did not make in the app (always-on, tile) also posts the "open the app" notice. */
    private fun fail(failure: Failure, cmd: ServiceCommand) {
        down()
        VpnState.set(this, VpnStatus.Failed(failure))
        ServiceControl.openAppNotice(cmd, failure)?.let { Notices.cannotConnect(this, it) }
        stop()
    }

    private fun down() {
        watched = null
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
        const val EXTRA_PROFILE = "org.novrin.vpn.extra.PROFILE"

        /** [profile]: the profile's name, for [ServiceControl.ACTION_CONNECT]. */
        fun start(c: Context, action: String, profile: String? = null) {
            val i = Intent(c, NovrinVpnService::class.java).setAction(action)
            if (profile != null) i.putExtra(EXTRA_PROFILE, profile)
            if (action == ServiceControl.ACTION_DISCONNECT) c.startService(i) else c.startForegroundService(i)
        }
    }
}
