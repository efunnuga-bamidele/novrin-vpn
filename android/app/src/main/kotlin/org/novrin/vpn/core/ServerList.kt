package org.novrin.vpn.core

import java.text.Normalizer
import java.util.Locale

/** One Surfshark location from the server list: the least loaded server of its Country – City. */
data class Location(
    val country: String,
    val city: String,
    val countryCode: String,
    val host: String,
    val publicKey: String,
    val load: Double,
) {
    /** "Country – City" (en dash), as the desktop names a location. */
    val name: String get() = "$country – $city"
}

/**
 * Surfshark's public list (SS_API on the desktop), read as SS_PY in linux/bin/novrin-vpn does:
 * a JSON array; only objects whose country, location, connectionName and pubKey are strings,
 * country and city (trimmed) printable text of 1-64 characters, connectionName a name under
 * surfshark.com and pubKey a WireGuard key are kept; one per "Country – City", the least loaded
 * (the first on a tie; a load that is not a number counts as 100); sorted by name, ignoring case.
 */
object ServerList {
    const val URL = "https://api.surfshark.com/v4/server/clusters/generic"
    /** The desktop's curl --max-filesize. */
    const val MAX_BYTES = 8388608

    private val HOST = Regex("""[a-z0-9-]+(\.[a-z0-9-]+)*\.surfshark\.com""")
    private val KEY = Regex("[A-Za-z0-9+/]{43}=")
    private val CODE = Regex("[A-Za-z]{2}")

    private fun text(s: String) = s.codePointCount(0, s.length) in 1..64 && s.none { it < ' ' || it == '\u007f' }

    // Python's str.strip(): Unicode whitespace, which Kotlin's isWhitespace covers but for U+0085.
    private fun strip(s: String) = s.trim { it.isWhitespace() || it == '\u0085' }

    /** The kept locations, or null when the body is not a JSON list or none is valid (keep the cache). */
    fun parse(json: String): List<Location>? {
        val data = try { Json.parse(json) } catch (_: IllegalArgumentException) { return null }
        if (data !is List<*>) return null
        val best = LinkedHashMap<String, Location>()
        for (e in data) {
            if (e !is Map<*, *>) continue
            val c = e["country"] as? String ?: continue
            val l = e["location"] as? String ?: continue
            val h = e["connectionName"] as? String ?: continue
            val k = e["pubKey"] as? String ?: continue
            val country = strip(c)
            val city = strip(l)
            if (!(text(country) && text(city) && HOST.matches(h) && KEY.matches(k))) continue
            val load = e["load"] as? Double ?: 100.0
            val code = (e["countryCode"] as? String)?.takeIf { CODE.matches(it) }?.uppercase(Locale.ROOT) ?: ""
            val loc = Location(country, city, code, h, k, load)
            val held = best[loc.name]
            if (held == null || load < held.load) best[loc.name] = loc
        }
        if (best.isEmpty()) return null
        return best.values.sortedWith(compareBy<Location> { it.name.uppercase(Locale.ROOT).lowercase(Locale.ROOT) }.thenBy { it.name })
    }

    private fun fold(s: String) =
        Normalizer.normalize(s, Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "").lowercase(Locale.ROOT)

    /** Every word of [query] in the country, city or country code, ignoring case and accents. */
    fun search(locations: List<Location>, query: String): List<Location> {
        val words = fold(query).split(Regex("\\s+")).filter { it.isNotEmpty() }
        if (words.isEmpty()) return locations
        return locations.filter { loc ->
            val fields = listOf(fold(loc.country), fold(loc.city), fold(loc.countryCode))
            words.all { w -> fields.any { it.contains(w) } }
        }
    }
}
