package org.novrin.vpn.ui

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.novrin.vpn.R
import org.novrin.vpn.core.ConfProblem
import org.novrin.vpn.core.ConfResult
import org.novrin.vpn.core.Fixtures
import org.novrin.vpn.core.WgConf
import org.novrin.vpn.data.AddResult

class ConfTextTest {
    @Test
    fun `every import problem has its own words`() {
        val texts = ConfProblem.entries.map(::confProblemText)
        assertEquals(ConfProblem.entries.size, texts.toSet().size)
    }

    @Test
    fun `an imported profile's message is what storing it answered`() {
        val imported = ConfResult.Imported(Fixtures.profile())
        assertEquals(UiMessage(R.string.profile_added), importMessage(imported) { AddResult.ADDED })
        assertEquals(UiMessage(R.string.profile_added_as, "home-2"), importMessage(imported) { AddResult.AddedAs("home-2") })
        assertEquals(UiMessage(R.string.profile_duplicate), importMessage(imported) { AddResult.DUPLICATE })
        assertEquals(UiMessage(R.string.import_failed), importMessage(imported) { AddResult.FAILED })
        assertEquals(UiMessage(R.string.profiles_unreadable), importMessage(imported) { AddResult.UNREADABLE })
    }

    @Test
    fun `a rejected import names its problem and stores nothing`() {
        var stored = 0
        val store = { _: org.novrin.vpn.core.Profile -> stored++; AddResult.ADDED }
        assertEquals(UiMessage(R.string.conf_not_wireguard), importMessage(ConfResult.Rejected(ConfProblem.NOT_WIREGUARD), store))
        assertEquals(UiMessage(R.string.conf_too_large), importMessage(ConfResult.Rejected(ConfProblem.TOO_LARGE), store))
        assertEquals(UiMessage(R.string.conf_bad_dns), importMessage(ConfResult.Rejected(ConfProblem.BAD_DNS), store))
        assertEquals(UiMessage(R.string.conf_no_peer), importMessage(ConfResult.Rejected(ConfProblem.NO_PEER), store))
        assertEquals(0, stored)
    }

    @Test
    fun `a scanned profile is named after its server's host`() {
        val r = parseQr(Fixtures.conf())
        assertTrue(r is ConfResult.Imported, r.toString())
        assertEquals("home.example.net", (r as ConfResult.Imported).profile.name)
        assertEquals("home.example.net", r.profile.endpointHost)
    }

    @Test
    fun `a scanned code that is not a WireGuard profile, or is too large, is rejected`() {
        assertEquals(ConfResult.Rejected(ConfProblem.NOT_WIREGUARD), parseQr("https://example.com/not-a-profile"))
        assertEquals(ConfResult.Rejected(ConfProblem.TOO_LARGE), parseQr(Fixtures.conf() + "#" + "x".repeat(WgConf.MAX_BYTES)))
    }
}
