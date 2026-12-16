package org.novrin.vpn.ui.look

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.semantics.semantics
import kotlinx.coroutines.launch
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos

private fun svg(d: String): Path = PathParser().parsePathString(d).toPath()

private fun rr(x: Int, y: Int, w: Int, h: Int, r: Int) =
    "M${x + r} ${y}H${x + w - r}A$r $r 0 0 1 ${x + w} ${y + r}V${y + h - r}A$r $r 0 0 1 ${x + w - r} ${y + h}" +
        "H${x + r}A$r $r 0 0 1 $x ${y + h - r}V${y + r}A$r $r 0 0 1 ${x + r} ${y}Z"

/** Emblem bodies on the 120 grid (tokens section 8): path, rotation, glyph centre. */
enum class EmblemShape(val d: String, val rotation: Float, val glyphY: Float = 60f) {
    Squircle(rr(16, 16, 88, 88, 30), -8f),
    SquircleR(rr(16, 16, 88, 88, 30), 8f),
    Disc("M60 14A46 46 0 1 1 60 106A46 46 0 1 1 60 14Z", 0f),
    Lozenge(rr(10, 28, 100, 64, 32), -10f),
}

/** White glyphs, centred on 0,0 of the 120 grid, with their stroke widths. */
enum class EmblemGlyph(val strokes: List<Pair<String, Float>>, val fills: List<String> = emptyList(), val rotation: Float = 0f) {
    Key(listOf("M-19.5 0A9.5 9.5 0 1 0 -0.5 0A9.5 9.5 0 1 0 -19.5 0Z" to 5.5f, "M0 0H24M16 0V9M23 0V7" to 5.5f), rotation = -30f),
    Refresh(listOf("M15 -7A17 17 0 1 0 16 7" to 6.5f), listOf("M6 -18L21 -12L12 0Z")),
    Power(listOf("M-13 -11A17 17 0 1 0 13 -11" to 6f, "M0 -21V-3" to 6f)),
    ExternalLink(listOf("M2 -14H-14V14H14V-2" to 5f, "M-2 2L16 -16M5 -16H16V-5" to 5f)),
}

/** The VPN tiles' mini emblems (mockup): shape and palette for each glyph. */
enum class MiniEmblem(val shape: EmblemShape, val glyph: EmblemGlyph, val palette: Palette) {
    Key(EmblemShape.SquircleR, EmblemGlyph.Key, Palette.Sky),
    Refresh(EmblemShape.Disc, EmblemGlyph.Refresh, Palette.Teal),
    Power(EmblemShape.Squircle, EmblemGlyph.Power, Palette.Violet),
    ExternalLink(EmblemShape.Lozenge, EmblemGlyph.ExternalLink, Palette.Indigo),
}

/** A glossy emblem (tokens section 8 recipe). [saturation] 1 = full, .45 = waiting. */
@Composable
fun Emblem(emblem: MiniEmblem, modifier: Modifier = Modifier, size: Dp = 40.dp, saturation: Float = 1f) {
    val body = svg(emblem.shape.d)
    val glyphStrokes = emblem.glyph.strokes.map { svg(it.first) to it.second }
    val glyphFills = emblem.glyph.fills.map(::svg)
    Canvas(modifier.size(size)) {
        withSaturation(saturation, 1f) {
            scale(this.size.width / 120f, this.size.height / 120f, Offset.Zero) {
                drawEmblem(emblem.shape, emblem.palette, body, glyphStrokes, glyphFills, emblem.glyph.rotation)
            }
        }
    }
}

private fun DrawScope.drawEmblem(
    shape: EmblemShape,
    p: Palette,
    body: Path,
    glyphStrokes: List<Pair<Path, Float>>,
    glyphFills: List<Path>,
    glyphRotation: Float,
) {
    // Resting drop shadow 0 6 12, c3 at .85.
    translate(0f, 6f) {
        rotate(shape.rotation, Offset(60f, 60f)) {
            drawPath(body, Brush.radialGradient(listOf(p.c3.copy(alpha = .5f), Color.Transparent), Offset(60f, 60f), 64f))
        }
    }
    rotate(shape.rotation, Offset(60f, 60f)) {
        // (1) body: linear (.15,0) > (.85,1), c1 0, c2 .48, c3 1.
        drawPath(body, Brush.linearGradient(0f to p.c1, .48f to p.c2, 1f to p.c3, start = Offset(18f, 0f), end = Offset(102f, 120f)))
        // (2) bottom shade: radial at 50% 105%, r .7, c3 .9 > 0.
        drawPath(body, Brush.radialGradient(listOf(p.c3.copy(alpha = .9f), p.c3.copy(alpha = 0f)), Offset(60f, 126f), 84f))
        // (3) top highlight: ellipse 46,20 rx 62 ry 34, white .78 > 0 downwards, clipped to the body.
        clipPath(body) {
            drawOval(
                Brush.verticalGradient(listOf(Color.White.copy(alpha = .78f), Color.Transparent), shape.glyphY - 74f, shape.glyphY - 6f),
                topLeft = Offset(46f - 62f, 20f - 34f), size = Size(124f, 68f),
            )
        }
        // Rim.
        drawPath(body, Color.White.copy(alpha = .32f), style = Stroke(1.5f))
    }
    // (5) glyph: a c3 shadow 3 below at .42, then white > #d4e0ff.
    val white = Brush.verticalGradient(listOf(Color.White, Color(0xFFD4E0FF)), -26f, 26f)
    for ((dy, brush, alpha) in listOf(Triple(3f, Brush.linearGradient(listOf(p.c3, p.c3)), .42f), Triple(0f, white, 1f))) {
        translate(60f, shape.glyphY + dy) {
            rotate(glyphRotation, Offset.Zero) {
                for ((path, w) in glyphStrokes) {
                    drawPath(path, brush, alpha, Stroke(w, cap = StrokeCap.Round, join = StrokeJoin.Round))
                }
                for (path in glyphFills) drawPath(path, brush, alpha)
            }
        }
    }
}

/** Draws [block] through a saturate/brightness filter when either is not 1 (CSS filter). */
internal fun DrawScope.withSaturation(saturation: Float, brightness: Float, block: DrawScope.() -> Unit) {
    if (saturation == 1f && brightness == 1f) {
        block()
        return
    }
    val m = ColorMatrix().apply { setToSaturation(saturation) }
    if (brightness != 1f) m.timesAssign(ColorMatrix(floatArrayOf(brightness, 0f, 0f, 0f, 0f, 0f, brightness, 0f, 0f, 0f, 0f, 0f, brightness, 0f, 0f, 0f, 0f, 0f, 1f, 0f)))
    drawIntoCanvas { c ->
        c.saveLayer(androidx.compose.ui.geometry.Rect(Offset.Zero, size), Paint().apply { colorFilter = ColorFilter.colorMatrix(m) })
        block()
        c.restore()
    }
}

private val GlobeBody = svg("M100 38A62 62 0 1 1 100 162A62 62 0 1 1 100 38Z")
private val OrbitFront = svg("M6 100A94 26 0 0 0 194 100")
private val OrbitFront2 = svg("M16 100A84 18 0 0 0 184 100")

/**
 * The VPN globe (200 grid): sphere, latitude and meridian lines, two orbit rings and the server dot.
 * Off is desaturated (.45, brightness .85); connecting adds a blue halo and ripples; connected turns
 * teal with a breathing teal halo. Meridians turn (9 s) and the dot breathes when motion is on.
 */
@Composable
fun GlobeEmblem(state: HeroState, modifier: Modifier = Modifier, size: Dp = 144.dp) {
    val palette = LocalStyle.current.palette
    // Only connecting loops: the globe turns and pulses. Idle and connected are still; on leaving
    // connecting it springs back to rest from wherever it was.
    val spinning = state == HeroState.Connecting && rememberLoopsAllowed()
    val last = remember { floatArrayOf(.125f, 1f) }
    val settleTurn = remember { Animatable(.125f) }
    val settleScale = remember { Animatable(1f) }
    val settle = motionSpec(spring<Float>(dampingRatio = .65f, stiffness = 300f))
    if (spinning) {
        last[0] = loopingFloat(.125f, 1.125f, 6000, reverse = false, easing = androidx.compose.animation.core.LinearEasing).value
        last[1] = loopingFloat(1f, 1.05f, 1600, rest = 1f).value
    }
    LaunchedEffect(spinning) {
        if (!spinning) {
            val t = last[0]
            settleTurn.snapTo(t); settleScale.snapTo(last[1])
            launch { settleTurn.animateTo(if (t - .125f > .5f) 1.125f else .125f, settle) }
            settleScale.animateTo(1f, settle)
            last[0] = .125f; last[1] = 1f
        }
    }
    val turn = if (spinning) last[0] else settleTurn.value
    val pulse = if (spinning) last[1] else settleScale.value
    Box(
        modifier.size(size).semantics { this[Looping] = spinning }.graphicsLayer { scaleX = pulse; scaleY = pulse },
        contentAlignment = Alignment.Center,
    ) {
        Ripples(state == HeroState.Connecting, size * .62f, Modifier.fillMaxSize())
        if (state != HeroState.Off) {
            val halo = if (state == HeroState.Connected) Color(0xA62DD4BF) else palette.glow.copy(alpha = .65f)
            Canvas(Modifier.fillMaxSize()) {
                drawCircle(Brush.radialGradient(0f to halo, .65f to Color.Transparent, radius = this.size.minDimension * .48f))
            }
        }
        Canvas(Modifier.fillMaxSize()) {
            val off = state == HeroState.Off
            withSaturation(if (off) .45f else 1f, if (off) .85f else 1f) {
                scale(this.size.width / 200f, this.size.height / 200f, Offset.Zero) {
                    drawGlobe(state == HeroState.Connected, turn, 1f, palette.emblem)
                }
            }
        }
    }
}

private fun DrawScope.drawGlobe(connected: Boolean, turn: Float, dot: Float, p: Palette) {
    val ring = Brush.horizontalGradient(
        0f to Color(0x33A5E4FF), .5f to Color(0xE6FFFFFF), 1f to Color(0x4D5EEAD4), startX = 6f, endX = 194f,
    )
    val c = Offset(100f, 100f)
    rotate(-18f, c) { drawOval(ring, Offset(6f, 74f), Size(188f, 52f), .55f, Stroke(3f)) }
    rotate(22f, c) { drawOval(ring, Offset(16f, 82f), Size(168f, 36f), .35f, Stroke(1.5f)) }
    val sphere = if (connected) {
        listOf(0f to Color(0xFFC8FFF4), .3f to Color(0xFF2DD4BF), .7f to Color(0xFF0F9488), 1f to Color(0xFF083D4A))
    } else {
        listOf(0f to p.c1, .3f to androidx.compose.ui.graphics.lerp(p.c1, p.c2, .6f), .7f to p.c2, 1f to p.c3)
    }
    // radialGradient cx .36 cy .3 r .8 of the sphere's box (38..162).
    drawPath(GlobeBody, Brush.radialGradient(*sphere.toTypedArray(), center = Offset(38f + 124f * .36f, 38f + 124f * .3f), radius = 124f * .8f))
    clipPath(GlobeBody) {
        val line = Color.White.copy(alpha = .3f)
        val s = Stroke(1.5f)
        drawOval(line, Offset(42f, 69f), Size(116f, 18f), style = s)
        drawOval(line, Offset(38f, 88f), Size(124f, 24f), style = s)
        drawOval(line, Offset(42f, 113f), Size(116f, 18f), style = s)
        for (k in 0 until 3) {
            val rx = 62f * abs(cos(2 * PI * (turn + k / 3f))).toFloat()
            drawOval(line, Offset(100f - rx, 38f), Size(rx * 2, 124f), style = s)
        }
        drawOval(
            Brush.verticalGradient(listOf(Color.White.copy(alpha = .7f), Color.Transparent), 40f, 92f),
            Offset(40f, 40f), Size(80f, 52f), alpha = .7f,
        )
    }
    // Specular glint: a small sharp highlight over the soft one, for the glossy 3D feel.
    drawCircle(Brush.radialGradient(listOf(Color.White.copy(alpha = .9f), Color.Transparent), Offset(74f, 64f), 10f), 10f, Offset(74f, 64f))
    drawCircle(Color.White.copy(alpha = .3f), 62f, c, style = Stroke(1.5f))
    rotate(-18f, c) {
        drawPath(OrbitFront, ring, style = Stroke(3.5f))
        drawCircle(Color.White, 5f * dot, Offset(147f, 122.5f))
    }
    rotate(22f, c) { drawPath(OrbitFront2, ring, .7f, Stroke(1.5f)) }
}
