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
    private const val WAIT_SECONDS = 5L

    /** An IPv4 address when there is one (Surfshark's tunnels are IPv4), else the first; null when none. */
    fun resolve(context: Context, host: String): String? {
        val cm = context.getSystemService(ConnectivityManager::class.java)
        val network = underlying(cm) ?: return null
        val addresses = try { network.getAllByName(host) } catch (_: IOException) { return null }
        return (addresses.firstOrNull { it is Inet4Address } ?: addresses.firstOrNull())?.hostAddress
    }

    private fun underlying(cm: ConnectivityManager): Network? {
        cm.activeNetwork?.let { n ->
            val caps = cm.getNetworkCapabilities(n)
            if (caps != null && !caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN)) return n
        }
        // The default is a VPN: listen (not request) for networks with internet. A NetworkRequest
        // asks for NOT_VPN unless told otherwise, so only real networks answer.
        val found = LinkedBlockingQueue<Network>()
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) { found.offer(network) }
        }
        cm.registerNetworkCallback(NetworkRequest.Builder().addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build(), callback)
        return try { found.poll(WAIT_SECONDS, TimeUnit.SECONDS) } finally { cm.unregisterNetworkCallback(callback) }
    }
}
