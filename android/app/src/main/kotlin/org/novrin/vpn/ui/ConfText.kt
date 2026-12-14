package org.novrin.vpn.ui

import org.novrin.vpn.R
import org.novrin.vpn.core.ConfProblem

/** Each import problem in plain words. */
fun confProblemText(p: ConfProblem): Int = when (p) {
    ConfProblem.TOO_LARGE -> R.string.conf_too_large
    ConfProblem.NOT_WIREGUARD -> R.string.conf_not_wireguard
    ConfProblem.ENDPOINT_NO_PORT -> R.string.conf_endpoint_no_port
    ConfProblem.ENDPOINT_NOT_ADDRESS -> R.string.conf_endpoint_not_address
    ConfProblem.BAD_PRIVATE_KEY -> R.string.conf_bad_private_key
    ConfProblem.NO_ADDRESS -> R.string.conf_no_address
    ConfProblem.BAD_ADDRESS -> R.string.conf_bad_address
    ConfProblem.BAD_DNS -> R.string.conf_bad_dns
}
