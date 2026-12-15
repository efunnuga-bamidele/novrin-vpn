package org.novrin.vpn.ui

import java.io.EOFException
import java.io.IOException
import java.net.SocketTimeoutException
import java.net.UnknownHostException
import javax.net.ssl.SSLHandshakeException
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import org.novrin.vpn.R

class ListFailureTextTest {
    @Test
    fun `each kind of failed list fetch says what failed`() {
        assertEquals(R.string.list_failed_dns to null, listFailureText(UnknownHostException("api.surfshark.com")))
        assertEquals(R.string.list_failed_timeout to null, listFailureText(SocketTimeoutException("read timed out")))
        assertEquals(R.string.list_failed_tls to null, listFailureText(SSLHandshakeException("bad certificate")))
        assertEquals(R.string.list_failed_other to "EOFException", listFailureText(EOFException()))
        assertEquals(R.string.list_failed_other to "IOException", listFailureText(IOException("HTTP 503")))
        assertEquals(R.string.list_failed_unreadable to null, listFailureText(null))
    }
}
