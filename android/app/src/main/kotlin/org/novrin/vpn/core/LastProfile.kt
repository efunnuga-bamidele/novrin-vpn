package org.novrin.vpn.core

/**
 * "Reconnect to my last profile": reconnect_last is on unless it says off (unset means on), and
 * last_profile is the profile last connected (recorded on every connect, whatever reconnect_last
 * says). The last line of a key wins.
 */
data class LastProfileState(val reconnectLast: Boolean = true, val profile: String? = null) {
    fun encode(): String = "reconnect_last=${if (reconnectLast) "on" else "off"}\nlast_profile=${profile ?: ""}\n"

    /** After a connect: that profile becomes the last one. */
    fun remember(connected: Profile) = copy(profile = connected.name)

    companion object {
        fun decode(text: String): LastProfileState {
            fun get(key: String) = text.lines().lastOrNull { it.startsWith("$key=") }?.substringAfter('=')
            return LastProfileState(reconnectLast = get("reconnect_last") != "off", profile = get("last_profile")?.ifEmpty { null })
        }

        /** From the 1.x last-location file: only reconnect_last carries over (no location is a profile). */
        fun fromOldLastLocation(text: String) = LastProfileState(reconnectLast = decode(text).reconnectLast)
    }
}

sealed interface QuickConnect {
    data class Connect(val profile: Profile) : QuickConnect
    data object NoProfile : QuickConnect
    /** The stored profiles cannot be opened now: not the same as none. */
    data object Unreadable : QuickConnect
}

/** Quick Connect, the Quick Settings tile and the always-on start all ask this. */
object LastProfile {
    /** The last profile when reconnect_last is on and it is still there, else the first (the only) one, else none. */
    fun quickConnect(state: LastProfileState, profiles: List<Profile>?): QuickConnect {
        if (profiles == null) return QuickConnect.Unreadable
        val name = pick(state, profiles.map { it.name })
        return profiles.firstOrNull { it.name == name }?.let { QuickConnect.Connect(it) } ?: QuickConnect.NoProfile
    }

    /** [quickConnect]'s choice by name alone, for the UI, which never holds a full profile: null with none stored. */
    fun pick(state: LastProfileState, names: List<String>): String? =
        state.profile?.takeIf { state.reconnectLast && it in names } ?: names.firstOrNull()
}
