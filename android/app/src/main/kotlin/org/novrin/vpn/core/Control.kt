package org.novrin.vpn.core

/** Why the VPN is down after a try; the app and the "open the app" notice say it in words. */
enum class Failure {
    /** No profile imported yet. */
    NO_PROFILE,
    /** The profile asked for is no longer stored. */
    PROFILE_GONE,
    /** The stored profiles are there but cannot be opened now: not the same as none. */
    PROFILES_LOCKED,
    NO_NETWORK,
    TUNNEL,
}

/** What the service is doing: shown by the app, the notification and the Quick Settings tile. */
sealed interface VpnStatus {
    data object Down : VpnStatus
    data class Connecting(val profile: String) : VpnStatus
    data class Connected(val profile: String) : VpnStatus
    data class Failed(val failure: Failure) : VpnStatus

    /** Up or on its way up: the tile shows on, a tap disconnects. */
    val active: Boolean get() = this is Connecting || this is Connected
}

/** What one start of the VPN service asks for. */
sealed interface ServiceCommand {
    data class Connect(val profileName: String) : ServiceCommand
    /** Quick Connect's profile ([LastProfile.quickConnect]), asked for by the Quick Settings tile. */
    data object Quick : ServiceCommand
    /** Quick Connect's profile, asked for by Android itself: always-on VPN (at boot too) or a restart. */
    data object AlwaysOn : ServiceCommand
    data object Disconnect : ServiceCommand
    /** The service's own start during a profile switch: keeps it a started service, does nothing else. */
    data object Stay : ServiceCommand
}

object ServiceControl {
    const val ACTION_CONNECT = "org.novrin.vpn.action.CONNECT"
    const val ACTION_QUICK = "org.novrin.vpn.action.QUICK_CONNECT"
    const val ACTION_DISCONNECT = "org.novrin.vpn.action.DISCONNECT"
    const val ACTION_STAY = "org.novrin.vpn.action.STAY"

    /**
     * How long Android's always-on start waits for a validated network before it looks the server
     * up: at boot it can come before the network does. Starts from the app or the tile wait less.
     */
    const val ALWAYS_ON_NETWORK_WAIT_SECONDS = 60L
    const val NETWORK_WAIT_SECONDS = 5L

    /**
     * The command for a start with [action]. Any other action, or none, is Android starting the
     * service itself (always-on VPN, or a restart): Quick Connect.
     */
    fun command(action: String?, profile: String?): ServiceCommand = when (action) {
        ACTION_CONNECT -> profile?.let { ServiceCommand.Connect(it) } ?: ServiceCommand.Quick
        ACTION_QUICK -> ServiceCommand.Quick
        ACTION_DISCONNECT -> ServiceCommand.Disconnect
        ACTION_STAY -> ServiceCommand.Stay
        else -> ServiceCommand.AlwaysOn
    }

    fun networkWaitSeconds(cmd: ServiceCommand): Long =
        if (cmd == ServiceCommand.AlwaysOn) ALWAYS_ON_NETWORK_WAIT_SECONDS else NETWORK_WAIT_SECONDS

    /**
     * The failure the "open the app" notice states after a start stays down, or null for none.
     * Every start the user did not make in the app (always-on, the tile) posts it, whatever the
     * failure; the app shows its own starts' failures itself.
     */
    fun openAppNotice(cmd: ServiceCommand, failure: Failure): Failure? = failure.takeIf { cmd !is ServiceCommand.Connect }

    /** Quick Connect's answer as the service acts on it: a profile, or stay down for this reason. */
    fun target(quick: QuickConnect): Pair<Profile?, Failure?> = when (quick) {
        is QuickConnect.Connect -> quick.profile to null
        QuickConnect.NoProfile -> null to Failure.NO_PROFILE
        QuickConnect.Unreadable -> null to Failure.PROFILES_LOCKED
    }

    /** The profile named [name] for an explicit connect, or why not; [profiles] null when the vault cannot be opened. */
    fun target(name: String, profiles: List<Profile>?): Pair<Profile?, Failure?> = when {
        profiles == null -> null to Failure.PROFILES_LOCKED
        else -> profiles.firstOrNull { it.name == name }?.let { it to null } ?: (null to (if (profiles.isEmpty()) Failure.NO_PROFILE else Failure.PROFILE_GONE))
    }
}

enum class TileAction { DISCONNECT, CONNECT, OPEN_APP }

object TileDecision {
    /**
     * A tap on the Quick Settings tile: on → disconnect; off without Android's VPN consent, or
     * with nothing Quick Connect can use → open the app; else Quick Connect.
     */
    fun onTap(status: VpnStatus, hasConsent: Boolean, quick: () -> QuickConnect): TileAction = when {
        status.active -> TileAction.DISCONNECT
        !hasConsent -> TileAction.OPEN_APP
        quick() is QuickConnect.Connect -> TileAction.CONNECT
        else -> TileAction.OPEN_APP
    }
}
