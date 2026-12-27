package dev.crossswift.androidliquidglass.components

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.graphics.Shape
import dev.crossswift.androidliquidglass.core.GlassSurface
import dev.crossswift.androidliquidglass.interaction.GlassDrag
import kotlin.math.roundToInt

/** The visible labels are also the lens source and the sole accessibility targets. */
@Composable
internal fun GlassSelectionRow(
    modifier: Modifier,
    count: Int,
    selected: Int,
    enabled: Boolean,
    shape: Shape,
    padding: Dp,
    expansion: Dp,
    motion: GlassDrag,
    glass: GlassSurface,
    onSelect: (Int) -> Unit,
    label: @Composable (Int, Boolean) -> Unit,
) {
    Box(modifier.fillMaxSize()) {
        Box(Modifier.fillMaxSize().then(glass.background))
        Box(Modifier.fillMaxSize().padding(padding).then(motion.input)) {
            Row(Modifier.fillMaxSize().then(glass.content).selectableGroup()) {
                repeat(count) { index ->
                    Box(
                        Modifier.weight(1f).fillMaxHeight().clip(shape)
                            .selectable(index == selected, enabled, Role.Tab) { onSelect(index) },
                        contentAlignment = Alignment.Center,
                    ) { label(index, index == motion.highlighted) }
                }
            }
            if (motion.highlighted in 0 until count) {
                Box(Modifier.layout { measurable, constraints ->
                    val step = constraints.maxWidth.toFloat() / count
                    val lift = motion.lift.value.coerceAtLeast(0f)
                    val dx = (expansion.toPx() * lift).roundToInt()
                    val dy = (8.dp.toPx() * lift).roundToInt()
                    val lens = measurable.measure(Constraints.fixed(
                        step.roundToInt() + 2 * dx, constraints.maxHeight + 2 * dy,
                    ))
                    layout(constraints.maxWidth, constraints.maxHeight) {
                        lens.placeRelative((motion.position.value * step).roundToInt() - dx, -dy)
                    }
                }.then(glass.indicator))
            }
        }
    }
}
