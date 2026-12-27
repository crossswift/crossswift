package dev.crossswift.androidliquidglass.core

import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import io.github.neoruaa.glasmio.core.defaultGlassColors
import io.github.neoruaa.glasmio.glass.NativeControlLensStyle
import io.github.neoruaa.glasmio.glass.glassBackdropSource
import io.github.neoruaa.glasmio.glass.navigationGlassBackground
import io.github.neoruaa.glasmio.glass.rememberNavigationInnerShadows
import io.github.neoruaa.glasmio.glass.render.Backdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberCanvasBackdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberCombinedBackdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberLayerBackdrop

/** Optical layers only. The caller owns layout, controls, gestures and accessibility. */
internal class GlassSurface(
    val background: Modifier,
    val content: Modifier,
    val indicator: Modifier,
)

@Composable
internal fun rememberGlassSurface(
    backdrop: GlassBackdrop,
    style: GlassStyle,
    lift: State<Float>,
): GlassSurface {
    val material = rememberLayerBackdrop()
    val content = rememberLayerBackdrop()
    val base = rememberCanvasBackdrop(style.baseColor)
    val page = rememberCombinedBackdrop(base, backdrop.layer)
    val scene = rememberCombinedBackdrop(page, material)
    val background = rememberNavigationBackground(page, style, lift)
    return remember(background, material, content, scene, style, lift) {
        GlassSurface(
            Modifier.glassBackdropSource(material).then(background),
            Modifier.glassBackdropSource(content),
            selectionLens(scene, content, style, lift, NativeControlLensStyle.TabBarIndicator),
        )
    }
}

@Composable
internal fun rememberNavigationBackground(
    page: Backdrop, style: GlassStyle, lift: State<Float>? = null,
): Modifier {
    val shadows = rememberNavigationInnerShadows(true, renderScale = 0.5f)
    val color = defaultGlassColors(style.dark).container
    return remember(page, style, lift, shadows, color) {
        Modifier.navigationGlassBackground(
            backdrop = page, shape = { style.shape }, containerColor = color,
            navigationMaterial = true, innerShadows = shadows, isDark = style.dark,
            pressProgressState = lift,
        )
    }
}
