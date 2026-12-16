package org.novrin.vpn.ui

import androidx.annotation.StringRes
import org.novrin.vpn.R
import org.novrin.vpn.core.ConfProblem
import org.novrin.vpn.core.ConfResult
import org.novrin.vpn.core.Profile
import org.novrin.vpn.core.WgConf
import org.novrin.vpn.data.AddResult

/** Each import problem in plain words. */
fun confProblemText(p: ConfProblem): Int = when (p) {
    ConfProblem.TOO_LARGE -> R.string.conf_too_large
    ConfProblem.NOT_WIREGUARD -> R.string.conf_not_wireguard
    ConfProblem.BAD_KEY -> R.string.conf_bad_key
    ConfProblem.NO_ADDRESS -> R.string.conf_no_address
    ConfProblem.BAD_ADDRESS -> R.string.conf_bad_address
    ConfProblem.BAD_DNS -> R.string.conf_bad_dns
    ConfProblem.BAD_MTU -> R.string.conf_bad_mtu
    ConfProblem.NO_PEER -> R.string.conf_no_peer
    ConfProblem.MULTIPLE_PEERS -> R.string.conf_multiple_peers
    ConfProblem.BAD_PUBLIC_KEY -> R.string.conf_bad_public_key
    ConfProblem.BAD_PRESHARED_KEY -> R.string.conf_bad_preshared_key
    ConfProblem.BAD_ALLOWED_IPS -> R.string.conf_bad_allowed_ips
    ConfProblem.BAD_ENDPOINT -> R.string.conf_bad_endpoint
    ConfProblem.BAD_KEEPALIVE -> R.string.conf_bad_keepalive
    ConfProblem.BAD_NAME -> R.string.conf_bad_name
}

/** A one-off snackbar message: a string resource, with the one name it may carry. */
data class UiMessage(@StringRes val id: Int, val arg: String? = null)

/** The message after an import: the parse's problem, else what [add] (storing the profile) answered. */
fun importMessage(result: ConfResult, add: (Profile) -> AddResult): UiMessage = when (result) {
    is ConfResult.Rejected -> UiMessage(confProblemText(result.problem))
    is ConfResult.Imported -> when (val added = add(result.profile)) {
        AddResult.ADDED -> UiMessage(R.string.profile_added)
        is AddResult.AddedAs -> UiMessage(R.string.profile_added_as, added.name)
        AddResult.DUPLICATE -> UiMessage(R.string.profile_duplicate)
        AddResult.FAILED -> UiMessage(R.string.import_failed)
        AddResult.UNREADABLE -> UiMessage(R.string.profiles_unreadable)
    }
}

/**
 * A scanned QR code's text as a profile. A code has no file name, so the profile is named after
 * its server's host ("myhome.duckdns.org"): the same code scanned twice is then a duplicate.
 */
fun parseQr(text: String): ConfResult = when (val r = WgConf.parse(WgConf.DEFAULT_NAME, text)) {
    is ConfResult.Imported -> ConfResult.Imported(r.profile.copy(name = WgConf.nameFrom(r.profile.endpointHost)))
    is ConfResult.Rejected -> r
}
