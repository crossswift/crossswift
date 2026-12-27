package dev.crossswift.androidliquidglass.interaction

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitHorizontalDragOrCancellation
import androidx.compose.foundation.gestures.awaitHorizontalTouchSlopOrCancellation
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import kotlin.math.roundToInt

internal class GlassDrag(
    val input: Modifier,
    val position: State<Float>,
    val lift: State<Float>,
    val highlighted: Int,
)

@Composable
internal fun rememberSelectionDrag(count: Int, selected: Int, enabled: Boolean, onSelect: (Int) -> Unit): GlassDrag {
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val commit by rememberUpdatedState(onSelect)
    var drag by remember(count, rtl, enabled) { mutableStateOf<Float?>(null) }
    val position = remember(count, rtl) { Animatable(selected.toFloat()) }
    val target = drag
    // The lens uses a single position throughout. Release starts at the last
    // drawn position, even when several pointer events arrived in one frame.
    LaunchedEffect(position, target, selected, enabled) {
        when {
            !enabled -> position.snapTo(selected.toFloat())
            target != null -> position.snapTo(target)
            else -> position.animateTo(selected.toFloat(), spring(dampingRatio = 0.8f, stiffness = 640f))
        }
    }
    val lift = animateFloatAsState(if (target == null) 0f else 1f, spring(stiffness = 550f), label = "selectionLift")
    val input = if (!enabled) Modifier else Modifier.pointerInput(count, rtl) {
        fun indexAt(x: Float): Float {
            val fraction = x / size.width.coerceAtLeast(1)
            val index = (if (rtl) 1f - fraction else fraction) * count - 0.5f
            return index.coerceIn(0f, (count - 1).toFloat())
        }
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false)
            val start = awaitHorizontalTouchSlopOrCancellation(down.id) { change, _ ->
                change.consume()
            } ?: return@awaitEachGesture
            try {
                var pointer = start
                while (true) {
                    drag = indexAt(pointer.position.x)
                    pointer = awaitHorizontalDragOrCancellation(pointer.id) ?: break
                    if (!pointer.pressed) {
                        // A fast swipe may cross a segment boundary on the up event.
                        commit(indexAt(pointer.position.x).roundToInt())
                        break
                    }
                    pointer.consume()
                }
            } finally {
                drag = null
            }
        }
    }
    return GlassDrag(input, position.asState(), lift, target?.roundToInt() ?: selected)
}
