package org.novrin.vpn.ui

import org.novrin.vpn.core.Location
import org.novrin.vpn.core.VpnStatus

/** A location as the screens show it: "Germany, Berlin" with the country's flag. */
data class Place(val country: String, val city: String, val code: String) {
    val label: String get() = if (city.isEmpty()) country else "$country, $city"
    val flag: String get() = flagEmoji(code)
}

/**
 * The place named [name] ("Country – City", as the service and the last-location store name it):
 * from the list when it is there (for its country code), else from the name alone (no flag).
 */
fun placeOf(name: String, locations: List<Location>?): Place {
    locations?.firstOrNull { it.name == name }?.let { return Place(it.country, it.city, it.countryCode) }
    val country = name.substringBefore(" – ")
    return Place(country, name.substringAfter(" – ", ""), "")
}

/** The flag emoji for a two-letter country code ("GB" for Surfshark's "UK" too); "" for none. */
fun flagEmoji(code: String): String {
    val c = code.uppercase().let { if (it == "UK") "GB" else it }
    if (c.length != 2 || !c.all { it in 'A'..'Z' }) return ""
    return c.map { String(Character.toChars(0x1F1E6 + (it - 'A'))) }.joinToString("")
}

/** "mm:ss", or "h:mm:ss" from an hour. */
fun clock(seconds: Long): String {
    val s = seconds.coerceAtLeast(0)
    val (h, m, r) = Triple(s / 3600, s / 60 % 60, s % 60)
    return if (h > 0) "%d:%02d:%02d".format(h, m, r) else "%02d:%02d".format(m, r)
}

/**
 * When the tunnel came up, after a status change from [prev] to [next] at [now]: kept while it
 * stays connected to the same location, restarted on a new connect, cleared otherwise.
 */
fun connectedAtAfter(prev: VpnStatus, next: VpnStatus, prevAt: Long?, now: Long): Long? = when {
    next !is VpnStatus.Connected -> null
    prev == next && prevAt != null -> prevAt
    else -> now
}

/** What Connect connects to: the chosen location, else the last one, when the list has it. */
fun connectTarget(chosen: String?, last: String?, locations: List<Location>?): Location? =
    (chosen ?: last)?.let { name -> locations?.firstOrNull { it.name == name } }

/** The location the tunnel is up on or on its way to; null while it is down. */
fun inUse(status: VpnStatus): String? = when (status) {
    is VpnStatus.Connected -> status.location
    is VpnStatus.Connecting -> status.location
    else -> null
}

/** Whether a pick of [loc] in the list switches the tunnel: while it is up (or on its way) to another location. */
fun pickSwitches(status: VpnStatus, loc: Location): Boolean = status.active && inUse(status) != loc.name
