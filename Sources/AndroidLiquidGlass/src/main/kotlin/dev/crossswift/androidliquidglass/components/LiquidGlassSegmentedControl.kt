package dev.crossswift.androidliquidglass.components

import androidx.compose.foundation.background
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import dev.crossswift.androidliquidglass.core.GlassStyle
import dev.crossswift.androidliquidglass.core.GlassSurface
import dev.crossswift.androidliquidglass.core.selectionLens
import dev.crossswift.androidliquidglass.interaction.rememberSelectionDrag
import io.github.neoruaa.glasmio.glass.NativeControlLensStyle
import io.github.neoruaa.glasmio.glass.glassBackdropSource
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberCanvasBackdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberCombinedBackdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberLayerBackdrop

@Composable
fun LiquidGlassSegmentedControl(
    count: Int,
    selected: Int,
    dark: Boolean,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    label: @Composable (index: Int, highlighted: Boolean) -> Unit,
) {
    if (count <= 0) return
    val motion = rememberSelectionDrag(count, selected, enabled, onSelect)
    val style = GlassStyle(dark)
    val track = rememberLayerBackdrop()
    val labels = rememberLayerBackdrop()
    val scene = rememberCombinedBackdrop(rememberCanvasBackdrop(style.baseColor), track)
    val glass = remember(scene, track, labels, style, motion.lift, count, motion.highlighted) {
        val fill = if (dark) Color(0x3D767680) else Color(0x1F767680)
        val divider = if (dark) Color(0x33FFFFFF) else Color(0x20000000)
        val background = Modifier.glassBackdropSource(track).background(fill, style.shape).drawBehind {
            val inset = 3.dp.toPx()
            val step = (size.width - 2 * inset) / count
            val half = 8.dp.toPx().coerceAtMost(center.y)
            for (index in 1 until count) {
                if (index == motion.highlighted || index - 1 == motion.highlighted) continue
                val x = inset + step * (if (layoutDirection == LayoutDirection.Rtl) count - index else index)
                drawLine(divider, Offset(x, center.y - half), Offset(x, center.y + half), 1.dp.toPx())
            }
        }
        val indicator = selectionLens(
            scene, labels, style, motion.lift, NativeControlLensStyle.SegmentedIndicator,
            restingColor = if (dark) Color(0xFF636366) else Color.White,
        )
        GlassSurface(background, Modifier.glassBackdropSource(labels), indicator)
    }
    GlassSelectionRow(modifier, count, selected, enabled, style.shape, 3.dp, 12.dp, motion, glass, onSelect, label)
}
