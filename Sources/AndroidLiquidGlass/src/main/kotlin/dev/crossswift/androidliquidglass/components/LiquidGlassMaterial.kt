package dev.crossswift.androidliquidglass.components

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.unit.dp
import dev.crossswift.androidliquidglass.core.GlassBackdrop
import dev.crossswift.androidliquidglass.core.GlassStyle
import io.github.neoruaa.glasmio.core.defaultGlassColors
import io.github.neoruaa.glasmio.glass.navigationGlassBackground
import io.github.neoruaa.glasmio.glass.rememberNavigationInnerShadows
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberCanvasBackdrop
import io.github.neoruaa.glasmio.glass.render.backdrops.rememberCombinedBackdrop

/** Observe the host's pointer pass without competing with its click and scroll targets.
 * SwiftUI may position the hit area as a separate sibling over the effect. */
class GlassTouch {
    internal var point by mutableStateOf<Offset?>(null)
    val observer = Modifier.pointerInput(this) {
        awaitEachGesture {
            val down = awaitFirstDown(false, PointerEventPass.Initial)
            point = down.position
            try {
                do {
                    val event = awaitPointerEvent(PointerEventPass.Final)
                    val pointer = event.changes.firstOrNull { it.id == down.id } ?: break
                    if ((pointer.position - down.position).getDistance() > viewConfiguration.touchSlop) break
                } while (pointer.pressed)
            } finally {
                point = null
            }
        }
    }
}

@Composable
fun liquidGlassMaterial(
    backdrop: GlassBackdrop?,
    style: GlassStyle,
    tint: Color? = null,
    clear: Boolean = false,
    prominent: Boolean = false,
    touch: GlassTouch? = null,
    pressed: Boolean = false,
): Modifier {
    val base = rememberCanvasBackdrop(style.baseColor)
    val scene = if (backdrop == null) base else rememberCombinedBackdrop(base, backdrop.layer)
    val shadows = rememberNavigationInnerShadows(true, renderScale = 0.5f)
    val fill = defaultGlassColors(style.dark).container
    var bounds by remember { mutableStateOf(Rect.Zero) }
    val held by remember(touch) { derivedStateOf { touch?.point?.let { bounds.contains(it) } == true } }
    val lift = animateFloatAsState(if (pressed || held) 1f else 0f, spring(0.72f, 580f), label = "glassPress")
    return remember(scene, style, fill, shadows, clear, prominent, tint, touch, lift) {
        val input = if (touch == null) Modifier else Modifier.onGloballyPositioned {
            bounds = it.boundsInRoot()
        }.graphicsLayer {
            scaleX = 1f + lift.value * 0.045f
            scaleY = 1f + lift.value * 0.07f
        }
        input.navigationGlassBackground(
            backdrop = scene, shape = { style.shape }, containerColor = fill,
            navigationMaterial = true, innerShadows = shadows, isDark = style.dark,
            pressProgressState = lift, materialTint = tint?.takeUnless { prominent },
            prominentTint = tint.takeIf { prominent },
            overlayColor = if (prominent && tint != null) tint.copy(alpha = 0.82f) else Color.Transparent,
            blurRadius = if (clear) 3.dp else 14.dp,
            materialPaintAlpha = if (clear) 0.28f else 1f,
            preserveBackdropColors = clear,
            shadowAlpha = 0.55f,
        )
    }
}
