package org.novrin.vpn.core

/**
 * The service's checks on a tunnel that is up. The server's Endpoint is a host name whose address
 * can change (a home server's does), and the name is looked up once per connect. WireGuard
 * handshakes again at least every two minutes while keepalive (25 s) runs, so a latest handshake
 * older than [STALE_MS] means the server is not answering at the address in use: look the name up
 * again (outside the tunnel) and put a changed address in. Until the first handshake the tunnel
 * carries nothing yet, so the status stays Connecting.
 */
object Watchdog {
    const val CHECK_MS = 60_000L
    const val STALE_MS = 180_000L
    /** Checks while waiting for the first handshake, for [FIRST_WINDOW_MS] after the tunnel comes up. */
    const val FIRST_CHECK_MS = 1_000L
    const val FIRST_WINDOW_MS = 30_000L

    /**
     * Look the name up again: neither a handshake ([handshakeMs], epoch ms, 0 for none yet) nor a
     * lookup ([resolvedMs]) for [STALE_MS], so a dead server is looked up at most that often.
     */
    fun shouldResolve(nowMs: Long, handshakeMs: Long, resolvedMs: Long): Boolean =
        nowMs - maxOf(handshakeMs, resolvedMs) >= STALE_MS

    /** Put the looked-up address in only when there is one and it is new. */
    fun shouldReapply(inUse: String, resolved: String?): Boolean = resolved != null && resolved != inUse

    /** Connected once the server has answered (a handshake), Connecting until then. */
    fun status(profile: String, handshakeMs: Long): VpnStatus =
        if (handshakeMs > 0L) VpnStatus.Connected(profile) else VpnStatus.Connecting(profile)

    /** When to check next: soon while waiting for the first handshake just after coming up, else [CHECK_MS]. */
    fun nextCheckMs(sinceUpMs: Long, handshakeMs: Long): Long =
        if (handshakeMs == 0L && sinceUpMs < FIRST_WINDOW_MS) FIRST_CHECK_MS else CHECK_MS
}
