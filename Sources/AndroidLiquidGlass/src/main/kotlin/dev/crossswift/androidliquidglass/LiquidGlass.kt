package dev.crossswift.androidliquidglass

import android.os.Build
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalView
import dev.crossswift.androidliquidglass.core.GlassBackdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberLayerBackdrop

internal fun supportsGlass(api: Int, accelerated: Boolean) = api >= 33 && accelerated

@Composable
fun liquidGlassSupported(): Boolean =
    supportsGlass(Build.VERSION.SDK_INT, LocalView.current.isHardwareAccelerated)

/** A null result tells the host to keep its existing material and interaction. */
@Composable
fun rememberGlassBackdrop(): GlassBackdrop? {
    if (!liquidGlassSupported()) return null
    val layer = rememberLayerBackdrop()
    return remember(layer) { GlassBackdrop(layer) }
}
