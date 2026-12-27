package dev.crossswift.swiftui

import android.os.Build
import android.view.ViewTreeObserver
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.neverEqualPolicy
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionOnScreen
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlin.math.ceil

// Only siblings above the source may sample it. A layer cannot record itself.
internal class GlassBackdrop(val layer: GraphicsLayer) {
    var origin by mutableStateOf(Offset.Unspecified)
    // A separate dialog window does not share the host's draw invalidations.
    // Only the sampling draw pass reads this state, never the recording pass.
    var frame by mutableStateOf(layer, neverEqualPolicy())
        private set

    fun invalidateSample() { frame = layer }
}

internal val LocalGlassBackdrop = staticCompositionLocalOf<GlassBackdrop?> { null }
internal val LocalSheetSurface = staticCompositionLocalOf { false }

@Composable
internal fun rememberBackdrop(enabled: Boolean, crossWindow: Boolean = false): GlassBackdrop? {
    if (!enabled || Build.VERSION.SDK_INT < 31) return null
    val layer = rememberGraphicsLayer()
    val source = remember(layer) { GlassBackdrop(layer) }
    if (crossWindow) {
        val host = LocalView.current
        DisposableEffect(host, source) {
            val observer = host.viewTreeObserver
            val listener = ViewTreeObserver.OnDrawListener { source.invalidateSample() }
            observer.addOnDrawListener(listener)
            onDispose {
                if (observer.isAlive) observer.removeOnDrawListener(listener)
            }
        }
    }
    return source
}

internal fun Modifier.recordBackdrop(source: GlassBackdrop?): Modifier {
    if (source == null) return this
    return onGloballyPositioned { source.origin = it.positionOnScreen() }
        .drawWithContent {
            source.layer.record { this@drawWithContent.drawContent() }
            drawLayer(source.layer)
        }
}

// Replay only the area behind the glass plus a margin for the blur kernel.
// Screen coordinates also work for the sheet, which has its own window.
@Composable
internal fun Modifier.glassBackdrop(source: GlassBackdrop?, radius: Dp): Modifier {
    if (source == null || radius <= 0.dp) return this
    var origin by remember(source) { mutableStateOf(Offset.Unspecified) }
    return onGloballyPositioned { origin = it.positionOnScreen() }
        .drawWithCache {
            // Sample at one pixel per dp. Keep the overlay, rim and labels at
            // full display resolution even as a sheet changes height.
            val reduction = density.coerceAtLeast(1f)
            val margin = radius.toPx()
            val px = margin / reduction
            val bounds = IntSize(
                ceil((size.width + 2 * margin) / reduction).toInt(),
                ceil((size.height + 2 * margin) / reduction).toInt(),
            )
            val sample = obtainGraphicsLayer().apply {
                clip = true
                colorFilter = ColorFilter.colorMatrix(ColorMatrix().apply { setToSaturation(1.45f) })
                renderEffect = BlurEffect(px, px, TileMode.Clamp)
            }
            onDrawWithContent {
                val frame = source.frame
                val offset = source.origin - origin
                if (offset.x.isFinite() && offset.y.isFinite() && !frame.isReleased) {
                    sample.record(size = bounds) {
                        scale(1f / reduction, pivot = Offset.Zero) {
                            translate(offset.x + margin, offset.y + margin) { drawLayer(frame) }
                        }
                    }
                    translate(-margin, -margin) {
                        scale(reduction, pivot = Offset.Zero) { drawLayer(sample) }
                    }
                }
                drawContent()
            }
        }
}
