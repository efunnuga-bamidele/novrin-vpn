package org.novrin.vpn.ui.look

import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color

/**
 * A colour style (tokens section 10): backdrop, accent, glow, selected fill and emblem tints.
 * Status colours (ok, attention, unknown) and text colours are shared by every style.
 */
data class StylePalette(
    /** Backdrop base, linear 175deg at 0, 45%, 100%. */
    val base: List<Color>,
    /** Backdrop radial glows: top-left and bottom-right. */
    val glowA: Color,
    val glowB: Color,
    /** Accent gradient, 135deg at 0, 50%, 100% (buttons, switch, swatch). */
    val accent: List<Color>,
    /** Button halo and connecting glow. */
    val glow: Color,
    /** Selected row fill. */
    val selected: Color,
    /** Emblem and chip tints. */
    val emblem: Palette,
    /** Hero linear 170deg (two stops) and its radial glow, off and connecting. */
    val heroOff: List<Color>,
    val heroOffGlow: Color,
    val heroConnecting: List<Color>,
    val heroConnectingGlow: Color,
)

enum class NovrinStyle(val palette: StylePalette) {
    Novrin(
        StylePalette(
            base = listOf(Color(0xFF131B4A), Color(0xFF0E1330), Color(0xFF0A0E25)),
            glowA = Color(0x753554D1), glowB = Color(0x4214B8A6),
            accent = listOf(Color(0xFF4A6CF0), Color(0xFF3554D1), Color(0xFF14A89A)),
            glow = Color(0xBF3554D1), selected = Color(0x733554D1),
            emblem = Palette.Brand,
            heroOff = listOf(Color(0xFF1B2358), Color(0xFF10163A)), heroOffGlow = Color(0x4D3554D1),
            heroConnecting = listOf(Color(0xFF3554D1), Color(0xFF141C55)), heroConnectingGlow = Color(0x6B7DD3FC),
        ),
    ),
    Violet(
        StylePalette(
            base = listOf(Color(0xFF26124A), Color(0xFF180D33), Color(0xFF100A26)),
            glowA = Color(0x667C3AED), glowB = Color(0x3DDB2777),
            accent = listOf(Color(0xFF9D6BFF), Color(0xFF7C3AED), Color(0xFFC026D3)),
            glow = Color(0xBF7C3AED), selected = Color(0x737C3AED),
            emblem = Palette(Color(0xFFE9D5FF), Color(0xFF8B5CF6), Color(0xFF4A1772)),
            heroOff = listOf(Color(0xFF2E1A5C), Color(0xFF180F3A)), heroOffGlow = Color(0x4D7C3AED),
            heroConnecting = listOf(Color(0xFF6D28D9), Color(0xFF2A1060)), heroConnectingGlow = Color(0x6BF0ABFC),
        ),
    ),
    Emerald(
        StylePalette(
            base = listOf(Color(0xFF08302B), Color(0xFF062420), Color(0xFF041815)),
            glowA = Color(0x2E059669), glowB = Color(0x420D9488),
            accent = listOf(Color(0xFF34D399), Color(0xFF059669), Color(0xFF0F766E)),
            glow = Color(0xBF10B981), selected = Color(0x73059669),
            emblem = Palette(Color(0xFFA7F3D0), Color(0xFF10B981), Color(0xFF064E3B)),
            heroOff = listOf(Color(0xFF0F3D36), Color(0xFF082420)), heroOffGlow = Color(0x4D10B981),
            heroConnecting = listOf(Color(0xFF047857), Color(0xFF06302A)), heroConnectingGlow = Color(0x4D34D399),
        ),
    ),
    Ember(
        StylePalette(
            base = listOf(Color(0xFF3A1A10), Color(0xFF26110B), Color(0xFF1A0C08)),
            glowA = Color(0x3DEA580C), glowB = Color(0x38F59E0B),
            accent = listOf(Color(0xFFFB923C), Color(0xFFEA580C), Color(0xFFD97706)),
            glow = Color(0xBFEA580C), selected = Color(0x73C2410C),
            emblem = Palette(Color(0xFFFED7AA), Color(0xFFF97316), Color(0xFF7C2D12)),
            heroOff = listOf(Color(0xFF45200F), Color(0xFF26110B)), heroOffGlow = Color(0x4DEA580C),
            heroConnecting = listOf(Color(0xFFC2410C), Color(0xFF4A1C0A)), heroConnectingGlow = Color(0x4DFB923C),
        ),
    ),
    ;

    companion object {
        /** The style saved under [name], or the default (Novrin) for anything else. */
        fun parse(name: String?): NovrinStyle = entries.firstOrNull { it.name == name?.trim() } ?: Novrin
    }
}

/** The colour style in use. */
val LocalStyle = staticCompositionLocalOf { NovrinStyle.Novrin }

/** The accent as a 135deg gradient. */
fun StylePalette.accentBrush() = cssLinear(135f, 0f to accent[0], .5f to accent[1], 1f to accent[2])
