package org.novrin.vpn.data

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.URL
import javax.net.ssl.HttpsURLConnection
import org.novrin.vpn.core.Location
import org.novrin.vpn.core.ServerList

sealed interface ServerListResult {
    data class Ok(val locations: List<Location>, val fromCache: Boolean) : ServerListResult
    /** No list fetched and none cached; [error] is what failed, or null when the answer was not a list. */
    data class Unavailable(val error: IOException?) : ServerListResult
}

/**
 * Surfshark's public server list, as the desktop's surfshark sync: a plain HTTPS GET (no account,
 * cookie or header of this phone), at most [ServerList.MAX_BYTES]; the cache (the raw body, in
 * app-private storage) is replaced only by a body that [ServerList.parse] accepts, and a failed
 * fetch falls back to it. [load] refreshes a cache older than a day, as the desktop does.
 * Blocking network and file I/O: call off the main thread.
 */
class ServerRepository(
    private val cacheFile: File,
    private val fetch: () -> ByteArray = ::download,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    fun cached(): List<Location>? =
        try { ServerList.parse(cacheFile.readText(Charsets.UTF_8)) } catch (_: IOException) { null }

    fun refresh(): ServerListResult {
        var error: IOException? = null
        val body = try { fetch() } catch (e: IOException) { error = e; null }
        val fresh = body?.let { ServerList.parse(String(it, Charsets.UTF_8)) }
        if (fresh != null) {
            try { writeAtomically(cacheFile, body) } catch (_: IOException) { /* the list still works this time */ }
            return ServerListResult.Ok(fresh, fromCache = false)
        }
        return cached()?.let { ServerListResult.Ok(it, fromCache = true) } ?: ServerListResult.Unavailable(error)
    }

    fun load(): ServerListResult {
        val age = clock() - cacheFile.lastModified()
        if (cacheFile.isFile && age in 0..MAX_AGE_MS) cached()?.let { return ServerListResult.Ok(it, fromCache = true) }
        return refresh()
    }

    companion object {
        const val MAX_AGE_MS = 86_400_000L
        private const val TIMEOUT_MS = 10_000

        fun download(): ByteArray {
            val conn = URL(ServerList.URL).openConnection() as HttpsURLConnection
            try {
                conn.connectTimeout = TIMEOUT_MS
                conn.readTimeout = TIMEOUT_MS
                conn.useCaches = false
                conn.instanceFollowRedirects = false
                if (conn.responseCode != HttpsURLConnection.HTTP_OK) throw IOException("HTTP ${conn.responseCode}")
                if (conn.contentLengthLong > ServerList.MAX_BYTES) throw IOException("list too large")
                return conn.inputStream.use { readCapped(it, ServerList.MAX_BYTES) }
            } finally {
                conn.disconnect()
            }
        }

        /** All of [input], or IOException once it passes [cap] bytes. */
        fun readCapped(input: InputStream, cap: Int): ByteArray {
            val out = ByteArrayOutputStream()
            val buf = ByteArray(8192)
            while (true) {
                val n = input.read(buf)
                if (n < 0) return out.toByteArray()
                if (out.size() + n > cap) throw IOException("list too large")
                out.write(buf, 0, n)
            }
        }
    }
}
