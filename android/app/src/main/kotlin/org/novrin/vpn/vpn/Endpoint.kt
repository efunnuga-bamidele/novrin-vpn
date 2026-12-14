package org.novrin.vpn.vpn

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import java.io.IOException
import java.net.Inet4Address
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit

/**
 * Resolves a server's host name before the tunnel comes up, on a network that is not a VPN, so it
 * works while Android blocks connections without VPN (the VPN app itself is let through) and while
 * another tunnel of ours is still up. The address goes into the config, so the WireGuard library
 * never looks the name up itself.
 */
object Endpoint {
    /**
     * An IPv4 address when there is one (Surfshark's tunnels are IPv4), else the first; null when
     * none. Waits up to [waitSeconds] for a network to come up (always-on at boot).
     */
    fun resolve(context: Context, host: String, waitSeconds: Long): String? {
        val cm = context.getSystemService(ConnectivityManager::class.java)
        val network = underlying(cm, waitSeconds) ?: return null
        val addresses = try { network.getAllByName(host) } catch (_: IOException) { return null }
        return (addresses.firstOrNull { it is Inet4Address } ?: addresses.firstOrNull())?.hostAddress
    }

    /**
     * A validated network that is not a VPN: listen (not request) for one with internet, which
     * answers at once for one already up. A NetworkRequest asks for NOT_VPN unless told otherwise,
     * so only real networks answer. None in time: the active network if it is not a VPN (a network
     * whose validation fails may still reach the server), else none.
     */
    private fun underlying(cm: ConnectivityManager, waitSeconds: Long): Network? {
        val found = LinkedBlockingQueue<Network>()
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) { found.offer(network) }
        }
        val request = NetworkRequest.Builder()
            .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
            .build()
        cm.registerNetworkCallback(request, callback)
        try {
            found.poll(waitSeconds, TimeUnit.SECONDS)?.let { return it }
        } finally {
            cm.unregisterNetworkCallback(callback)
        }
        val active = cm.activeNetwork ?: return null
        val caps = cm.getNetworkCapabilities(active) ?: return null
        return active.takeUnless { caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN) }
    }
}
