package org.novrin.vpn.ui

import org.novrin.vpn.core.VpnStatus

/** "mm:ss", or "h:mm:ss" from an hour. */
fun clock(seconds: Long): String {
    val s = seconds.coerceAtLeast(0)
    val (h, m, r) = Triple(s / 3600, s / 60 % 60, s % 60)
    return if (h > 0) "%d:%02d:%02d".format(h, m, r) else "%02d:%02d".format(m, r)
}

/**
 * When the tunnel came up, after a status change from [prev] to [next] at [now]: kept while it
 * stays connected to the same profile, restarted on a new connect, cleared otherwise.
 */
fun connectedAtAfter(prev: VpnStatus, next: VpnStatus, prevAt: Long?, now: Long): Long? = when {
    next !is VpnStatus.Connected -> null
    prev == next && prevAt != null -> prevAt
    else -> now
}
