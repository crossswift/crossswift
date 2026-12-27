package dev.crossswift.androidliquidglass.components

import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.progressSemantics
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.input.pointer.PointerInputScope
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import dev.crossswift.androidliquidglass.core.GlassTrack
import dev.crossswift.androidliquidglass.core.ThumbHalfWidth
import io.github.neoruaa.glasmio.glass.NativeControlLensStyle
import kotlin.math.roundToInt

/** Reports intermediate values while tracking and one final value on release. */
@Composable
fun LiquidGlassSlider(
    value: Double,
    onValueChange: (value: Double, finished: Boolean) -> Unit,
    minValue: Double, maxValue: Double, stepValue: Double,
    tint: Color, dark: Boolean,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
) {
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val span = (maxValue - minValue).coerceAtLeast(0.0)
    val active = enabled && span > 0
    val commit by rememberUpdatedState(onValueChange)
    var drag by remember(active, minValue, maxValue, stepValue, rtl) { mutableStateOf<Double?>(null) }
    var pressed by remember(active) { mutableStateOf(false) }
    fun snap(raw: Double): Double {
        val next = if (stepValue > 0) minValue + ((raw - minValue) / stepValue).roundToInt() * stepValue else raw
        return next.coerceIn(minValue, minValue + span)
    }
    fun PointerInputScope.valueAt(x: Float): Double {
        val inset = ThumbHalfWidth.toPx()
        val dx = if (rtl) size.width - x else x
        val f = ((dx - inset) / (size.width - 2 * inset).coerceAtLeast(1f)).coerceIn(0f, 1f)
        return snap(minValue + f * span)
    }
    fun finish() {
        val final = drag ?: return
        drag = null
        commit(final, true)
    }
    val displayed = drag ?: value
    val fraction = if (span > 0) ((displayed - minValue) / span).coerceIn(0.0, 1.0).toFloat() else 0f
    val input = if (!active) {
        Modifier.alpha(0.42f).semantics { disabled() }
    } else {
        Modifier.semantics {
            setProgress { target ->
                val next = snap(target.toDouble())
                if (next != displayed) commit(next, true)
                next != displayed
            }
        }.pointerInput(minValue, maxValue, stepValue, rtl) {
            detectTapGestures(
                onPress = {
                    pressed = true
                    try { tryAwaitRelease() } finally { pressed = false }
                },
                onTap = { commit(valueAt(it.x), true) },
            )
        }.pointerInput(minValue, maxValue, stepValue, rtl) {
            detectHorizontalDragGestures(
                onDragStart = { drag = valueAt(it.x) },
                onHorizontalDrag = { change, _ ->
                    val next = valueAt(change.position.x)
                    drag = next
                    commit(next, false)
                },
                onDragEnd = ::finish,
                onDragCancel = ::finish,
            )
        }
    }
    val track = if (dark) Color(0x40FFFFFF) else Color(0x22787880)
    GlassTrack(
        modifier.fillMaxSize().then(input)
            .progressSemantics(displayed.toFloat(), minValue.toFloat()..(minValue + span).toFloat()),
        NativeControlLensStyle.SliderThumb, dark, tint, pressed || drag != null, fraction,
    ) {
        val thickness = 6.dp.toPx()
        val inset = ThumbHalfWidth.toPx().coerceAtMost(size.width / 2f)
        val x = inset + (size.width - inset * 2) * fraction
        val left = Offset(thickness / 2, center.y)
        val right = Offset(size.width - thickness / 2, center.y)
        drawLine(track, left, right, thickness, StrokeCap.Round)
        drawLine(tint, if (rtl) right else left, Offset(if (rtl) size.width - x else x, center.y),
            thickness, StrokeCap.Round)
    }
}
