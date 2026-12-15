package org.novrin.vpn.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Test

class ServerListTest {
    private val all = ServerList.parse(Fixtures.serversJson()) ?: error("fixture did not parse")

    @Test
    fun `keeps only valid entries, one per Country – City, sorted by name`() {
        assertEquals(
            listOf("Albania – Tirana", "Brazil – São Paulo", "Curaçao – Willemstad", "Germany – Berlin",
                "Germany – Frankfurt am Main", "United Kingdom – London"),
            all.map { it.name },
        )
    }

    @Test
    fun `the least loaded entry wins, the first on a tie, and a missing or odd load counts as 100`() {
        val berlin = all.single { it.city == "Berlin" }
        assertEquals("de-ber-v2.prod.surfshark.com", berlin.host)
        assertEquals(12.5, berlin.load)
        assertEquals(100.0, all.single { it.city == "Frankfurt am Main" }.load)
        assertEquals(100.0, all.single { it.city == "London" }.load)
        assertEquals(100.0, all.single { it.city == "Willemstad" }.load)
    }

    @Test
    fun `country and city are trimmed, the server fields kept as given`() {
        val london = all.single { it.city == "London" }
        assertEquals("United Kingdom", london.country)
        assertEquals("GB", london.countryCode)
        assertEquals("uk-lon.prod.surfshark.com", london.host)
        assertEquals("VW5pdGVkS2luZ2RvbUxvbmRvbkZha2VQdWJsaWNLZXk=", london.publicKey)
    }

    @Test
    fun `each filter rule rejects its entry`() {
        fun one(fields: String) = ServerList.parse("""[{$fields}]""")
        val base = """"country":"France","location":"Paris","connectionName":"fr-par.prod.surfshark.com","pubKey":"${"A".repeat(43)}=""""
        assertEquals("France – Paris", one(base)?.single()?.name)
        assertNull(one(base.replace("fr-par.prod.surfshark.com", "fr-par.prod.surfshark.com.example")))
        assertNull(one(base.replace("fr-par.prod.surfshark.com", "surfshark.com")))
        assertNull(one(base.replace("fr-par.prod", "fr_par.prod")))
        assertNull(one(base.replace("\"${"A".repeat(43)}=\"", "\"${"A".repeat(44)}\"")))
        assertNull(one(base.replace("\"Paris\"", "\"\"")))
        assertNull(one(base.replace("\"Paris\"", "\"Pa\\u001fris\"")))
        assertNull(one(base.replace("\"Paris\"", "\"Pa\\u007fris\"")))
        assertNull(one(base.replace("\"Paris\"", "\"${"x".repeat(65)}\"")))
        assertEquals(64, one(base.replace("\"Paris\"", "\"${"é".repeat(64)}\""))?.single()?.city?.length)
        assertNull(one(base.replace("\"Paris\"", "null")))
        assertNull(one(base.replace(",\"location\":\"Paris\"", "")))
    }

    @Test
    fun `a unicode escape takes exactly four hex digits, no sign`() {
        assertEquals("A", Json.parse("\"\\u0041\""))
        for (bad in listOf("\"\\u-001\"", "\"\\u+041\"", "\"\\u004\"", "\"\\u00g1\"")) {
            assertThrows(IllegalArgumentException::class.java, { Json.parse(bad) }, bad)
        }
    }

    @Test
    fun `a body that is not a list of locations is refused, so the cache stays`() {
        for (bad in listOf("", "{}", "[]", "[1]", "[{\"country\":\"x\"}]", "[{", "not json", "[1,]", "[\"\\x\"]", "[] []")) {
            assertNull(ServerList.parse(bad), bad)
        }
    }

    @Test
    fun `Surfshark's live list (saved 2026-12-14) gives the desktop's 142 locations`() {
        val body = ServerListTest::class.java.getResource("/surfshark-live.json")?.readText() ?: error("surfshark-live.json fixture missing")
        val live = ServerList.parse(body) ?: error("the live list did not parse")
        assertEquals(142, live.size)
        assertEquals("Albania – Tirana", live.first().name)
        assertEquals("al-tia.prod.surfshark.com", live.first().host)
    }

    @Test
    fun `search ignores case and accents, over country, city and code`() {
        fun names(q: String) = ServerList.search(all, q).map { it.name }
        assertEquals(all, ServerList.search(all, "  "))
        assertEquals(listOf("Brazil – São Paulo"), names("sao"))
        assertEquals(listOf("Brazil – São Paulo"), names("SÃO PAU"))
        assertEquals(listOf("Curaçao – Willemstad"), names("curacao"))
        assertEquals(listOf("Germany – Berlin", "Germany – Frankfurt am Main"), names("de"))
        assertEquals(listOf("Germany – Frankfurt am Main"), names("germany frank"))
        assertEquals(listOf("United Kingdom – London"), names("gb"))
        assertEquals(emptyList<String>(), names("atlantis"))
    }
}
