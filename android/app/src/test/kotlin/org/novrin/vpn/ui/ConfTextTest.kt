package org.novrin.vpn.ui

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import org.novrin.vpn.core.ConfProblem

class ConfTextTest {
    @Test
    fun `every import problem has its own words`() {
        val texts = ConfProblem.entries.map(::confProblemText)
        assertEquals(ConfProblem.entries.size, texts.toSet().size)
    }
}
