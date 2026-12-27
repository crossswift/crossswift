package dev.crossswift.androidliquidglass.core

import androidx.compose.ui.Modifier
import io.github.neoruaa.glasmio.glass.glassBackdropSource
import io.github.neoruaa.glasmio.glass.render.backdrops.LayerBackdrop

/** Capture a sibling behind a glass surface, never the surface itself. */
class GlassBackdrop internal constructor(internal val layer: LayerBackdrop) {
    val source: Modifier = Modifier.glassBackdropSource(layer)
}
