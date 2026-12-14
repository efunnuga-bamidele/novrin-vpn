package org.novrin.vpn.core

/** Why the VPN is down after a try; the app and the "open the app" notice say it in words. */
enum class Failure { RECONNECT_OFF, NO_LAST_LOCATION, NO_KEY, NOT_LISTED, NO_NETWORK, TUNNEL }

/** What the service is doing: shown by the app, the notification and the Quick Settings tile. */
sealed interface VpnStatus {
    data object Down : VpnStatus
    data class Connecting(val location: String) : VpnStatus
    data class Connected(val location: String) : VpnStatus
    data class Failed(val failure: Failure) : VpnStatus

    /** Up or on its way up: the tile shows on, a tap disconnects. */
    val active: Boolean get() = this is Connecting || this is Connected
}

/** What one start of the VPN service asks for. */
sealed interface ServiceCommand {
    data class Connect(val location: String) : ServiceCommand
    /** The last location ("Reconnect to my last country"): Quick Connect, the tile, and Android's always-on start. */
    data object Quick : ServiceCommand
    data object Disconnect : ServiceCommand
}

object ServiceControl {
    const val ACTION_CONNECT = "org.novrin.vpn.action.CONNECT"
    const val ACTION_QUICK = "org.novrin.vpn.action.QUICK_CONNECT"
    const val ACTION_DISCONNECT = "org.novrin.vpn.action.DISCONNECT"

    /**
     * The command for a start with [action]. Any other action, or none, is Android starting the
     * service itself (always-on VPN, or a restart): connect to the last location.
     */
    fun command(action: String?, location: String?): ServiceCommand = when (action) {
        ACTION_CONNECT -> location?.let { ServiceCommand.Connect(it) } ?: ServiceCommand.Quick
        ACTION_DISCONNECT -> ServiceCommand.Disconnect
        else -> ServiceCommand.Quick
    }

    /** Quick Connect's answer as the service acts on it: a location, or stay down for this reason. */
    fun target(quick: QuickConnect): Pair<Location?, Failure?> = when (quick) {
        is QuickConnect.Connect -> quick.location to null
        QuickConnect.ReconnectLastOff -> null to Failure.RECONNECT_OFF
        QuickConnect.NoLastLocation -> null to Failure.NO_LAST_LOCATION
        QuickConnect.NoKey -> null to Failure.NO_KEY
        is QuickConnect.NotListed -> null to Failure.NOT_LISTED
    }
}

enum class TileAction { DISCONNECT, CONNECT, OPEN_APP }

object TileDecision {
    /**
     * A tap on the Quick Settings tile: on → disconnect; off without Android's VPN consent, or
     * with nothing Quick Connect can use → open the app; else connect to the last location.
     */
    fun onTap(status: VpnStatus, hasConsent: Boolean, quick: () -> QuickConnect): TileAction = when {
        status.active -> TileAction.DISCONNECT
        !hasConsent -> TileAction.OPEN_APP
        quick() is QuickConnect.Connect -> TileAction.CONNECT
        else -> TileAction.OPEN_APP
    }
}
