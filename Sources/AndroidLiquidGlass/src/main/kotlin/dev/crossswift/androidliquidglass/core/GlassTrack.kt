package dev.crossswift.androidliquidglass.core

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import io.github.neoruaa.glasmio.glass.NativeControlLensStyle
import io.github.neoruaa.glasmio.glass.glassBackdropSource
import io.github.neoruaa.glasmio.glass.nativeControlLens
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberCanvasBackdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberCombinedBackdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberLayerBackdrop
import io.github.neoruaa.glasmio.glass.render.drawPlainBackdrop
import kotlin.math.roundToInt

internal val ThumbHalfWidth = 18.dp

/** The lens samples the track only. Its center and the pointer mapping use the
 * resting geometry throughout the spring, including at the ends of the track. */
@Composable
internal fun GlassTrack(
    modifier: Modifier,
    style: NativeControlLensStyle,
    dark: Boolean,
    tint: Color,
    held: Boolean,
    fraction: Float,
    drawTrack: DrawScope.() -> Unit,
) {
    val lift = animateFloatAsState(
        if (held) 1f else 0f, spring(dampingRatio = 0.76f, stiffness = 550f), label = "thumbLift",
    )
    val track = rememberLayerBackdrop()
    val base = rememberCanvasBackdrop(if (dark) Color(0xFF1C1C1E) else Color.White)
    val scene = rememberCombinedBackdrop(base, track)
    val lens = remember(scene, style, dark, tint, lift) {
        Modifier.drawPlainBackdrop(
            backdrop = scene, shape = { CircleShape },
            effects = { nativeControlLens(style, lift.value, dark, tint = tint) },
        )
    }
    Box(modifier) {
        Canvas(Modifier.fillMaxSize().glassBackdropSource(track), onDraw = drawTrack)
        Box(Modifier.layout { measurable, constraints ->
            val width = constraints.maxWidth
            val height = constraints.maxHeight
            val half = ThumbHalfWidth.toPx().coerceAtMost(width / 2f)
            val inset = if (style == NativeControlLensStyle.SwitchThumb) 2.dp.toPx() else 0f
            val travel = (width - 2 * (half + inset)).coerceAtLeast(0f)
            val extra = 8.dp.toPx() * lift.value.coerceAtLeast(0f)
            val thumb = measurable.measure(Constraints.fixed(
                (2 * (half + extra)).roundToInt(),
                (24.dp.toPx() + 2 * extra).roundToInt(),
            ))
            layout(width, height) {
                val center = width / 2f + travel * (fraction - 0.5f)
                thumb.placeRelative((center - thumb.width / 2f).roundToInt(), (height - thumb.height) / 2)
            }
        }.then(lens))
    }
}
