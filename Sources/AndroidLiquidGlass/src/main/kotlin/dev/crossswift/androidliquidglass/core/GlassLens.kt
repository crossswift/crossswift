package dev.crossswift.androidliquidglass.core

import androidx.compose.runtime.State
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import io.github.neoruaa.glasmio.glass.NativeControlLensStyle
import io.github.neoruaa.glasmio.glass.nativeControlLens
import io.github.neoruaa.glasmio.glass.render.Backdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.LayerBackdrop
import io.github.neoruaa.glasmio.glass.render.drawPlainBackdrop

internal fun selectionLens(
    scene: Backdrop,
    content: LayerBackdrop,
    style: GlassStyle,
    lift: State<Float>,
    lens: NativeControlLensStyle,
    restingColor: Color = Color.Unspecified,
) =
    Modifier.drawPlainBackdrop(
        backdrop = scene, shape = { style.shape },
        effects = {
            nativeControlLens(
                style = lens, restingColor = restingColor,
                liftProgress = lift.value, isDark = style.dark, liftedContent = content,
            )
        },
    )
