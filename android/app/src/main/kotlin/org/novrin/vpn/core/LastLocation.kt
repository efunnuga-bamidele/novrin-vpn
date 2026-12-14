package org.novrin.vpn.core

/**
 * "Reconnect to my last country", as the desktop's vpn.conf: reconnect_last is on unless it says
 * off (unset means on), and last_location is the "Country – City" last connected (recorded on
 * every connect, whatever reconnect_last says). The last line of a key wins.
 */
data class LastLocationState(val reconnectLast: Boolean = true, val location: String? = null) {
    fun encode(): String = "reconnect_last=${if (reconnectLast) "on" else "off"}\nlast_location=${location ?: ""}\n"

    /** After a connect: that location becomes the last one. */
    fun remember(connected: Location) = copy(location = connected.name)

    companion object {
        fun decode(text: String): LastLocationState {
            fun get(key: String) = text.lines().lastOrNull { it.startsWith("$key=") }?.substringAfter('=')
            return LastLocationState(reconnectLast = get("reconnect_last") != "off", location = get("last_location")?.ifEmpty { null })
        }
    }
}

sealed interface QuickConnect {
    data class Connect(val location: Location) : QuickConnect
    /** reconnect_last is off. The desktop then connects NordVPN's fastest server; here: nothing to connect, open the app. */
    data object ReconnectLastOff : QuickConnect
    data object NoLastLocation : QuickConnect
    data object NoKey : QuickConnect
    /** The last location is no longer in the list (the desktop refuses a target it cannot use). */
    data class NotListed(val name: String) : QuickConnect
}

/** Quick Connect, the Quick Settings tile and the always-on start all ask this. */
object LastLocation {
    fun quickConnect(state: LastLocationState, hasKey: Boolean, locations: List<Location>): QuickConnect {
        if (!state.reconnectLast) return QuickConnect.ReconnectLastOff
        val name = state.location ?: return QuickConnect.NoLastLocation
        if (!hasKey) return QuickConnect.NoKey
        return locations.firstOrNull { it.name == name }?.let { QuickConnect.Connect(it) } ?: QuickConnect.NotListed(name)
    }
}
