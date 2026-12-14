package org.novrin.vpn.ui

import java.io.IOException
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import javax.net.ssl.SSLException
import org.novrin.vpn.R

/**
 * What failed when Surfshark's server list could not be loaded, in plain words: a string resource
 * and its one argument (the exception's class name for a failure with no words of its own).
 * [e] null: an answer came, but it was not a server list.
 */
fun listFailureText(e: IOException?): Pair<Int, String?> = when (e) {
    null -> R.string.list_failed_unreadable to null
    is UnknownHostException -> R.string.list_failed_dns to null
    is SocketTimeoutException -> R.string.list_failed_timeout to null
    is SSLException -> R.string.list_failed_tls to null
    else -> R.string.list_failed_other to e.javaClass.simpleName
}
