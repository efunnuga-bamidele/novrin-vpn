package org.novrin.vpn.ui.look

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.luminance
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

/** Every colour style keeps text and the shared status colours readable (WCAG AA, 4.5:1). */
class StylesTest {
    private fun contrast(fg: Color, bg: Color): Double {
        val a = fg.compositeOver(bg).luminance() + .05
        val b = bg.luminance() + .05
        return maxOf(a, b) / minOf(a, b).toDouble()
    }

    private val texts = mapOf(
        "text" to NovrinColors.Text, "text2" to NovrinColors.Text2, "text3" to NovrinColors.Text3,
        "ok" to NovrinColors.Ok, "attention" to NovrinColors.Attention, "unknown" to NovrinColors.Unknown,
    )

    /**
     * The glows' strength where text sits closest to their corners: the app bar takes about 78% of
     * the top-left glow, the first content row 55 to 60% (the full peak is under the status bar).
     */
    private val textGlow = .8f

    /** The backdrop's base stops, and each glow at [textGlow] over the stop beneath it. */
    private fun backdrops(p: StylePalette) =
        p.base + p.glowA.copy(alpha = p.glowA.alpha * textGlow).compositeOver(p.base[0]) +
            p.glowB.copy(alpha = p.glowB.alpha * textGlow).compositeOver(p.base[2])

    @Test
    fun `text and status colours reach 4,5 to 1 on every style's backdrop`() {
        for (style in NovrinStyle.entries) for (bg in backdrops(style.palette)) for ((name, fg) in texts) {
            val r = contrast(fg, bg)
            assertTrue(r >= 4.5, "$name on $style backdrop $bg: $r")
        }
    }

    @Test
    fun `hero text reaches AA on every style's off and connecting hero`() {
        for (style in NovrinStyle.entries) {
            val p = style.palette
            for (bg in p.heroOff + p.heroConnecting) {
                val r = contrast(NovrinColors.Text, bg)
                assertTrue(r >= 4.5, "text on $style hero $bg: $r")
            }
            // Under the glow's peak sits the 22 sp bold title: large text, AA 3:1.
            for (bg in listOf(p.heroOffGlow.compositeOver(p.heroOff[0]), p.heroConnectingGlow.compositeOver(p.heroConnecting[0]))) {
                val r = contrast(NovrinColors.Text, bg)
                assertTrue(r >= 3.0, "title on $style hero glow $bg: $r")
            }
            for (bg in p.heroOff) assertTrue(contrast(NovrinColors.Attention, bg) >= 4.5, "attention on $style hero $bg")
        }
    }

    @Test
    fun `attention is amber, never red`() {
        val (r, g, b) = Triple(NovrinColors.Attention.red, NovrinColors.Attention.green, NovrinColors.Attention.blue)
        val max = maxOf(r, g, b)
        val d = max - minOf(r, g, b)
        // Hue of a colour whose largest channel is red: 60 * (g - b) / d.
        assertTrue(max == r && d > 0f)
        val hsv = floatArrayOf(60f * (g - b) / d)
        assertTrue(hsv[0] in 30f..60f, "attention hue ${hsv[0]}")
    }

    @Test
    fun `an unknown saved name falls back to Novrin`() {
        assertTrue(NovrinStyle.parse("Violet\n") == NovrinStyle.Violet)
        assertTrue(NovrinStyle.parse("red") == NovrinStyle.Novrin)
        assertTrue(NovrinStyle.parse(null) == NovrinStyle.Novrin)
    }
}
