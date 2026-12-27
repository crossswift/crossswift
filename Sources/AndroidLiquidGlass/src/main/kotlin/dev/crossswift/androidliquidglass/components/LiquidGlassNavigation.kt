package dev.crossswift.androidliquidglass.components

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import dev.crossswift.androidliquidglass.core.GlassBackdrop
import dev.crossswift.androidliquidglass.core.GlassStyle
import dev.crossswift.androidliquidglass.core.rememberNavigationBackground
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberCanvasBackdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberCombinedBackdrop

/** A toolbar or search capsule. The host retains its label, focus and hit target. */
@Composable
fun liquidGlassNavigationSurface(backdrop: GlassBackdrop, style: GlassStyle): Modifier {
    val base = rememberCanvasBackdrop(style.baseColor)
    return rememberNavigationBackground(rememberCombinedBackdrop(base, backdrop.layer), style)
}
