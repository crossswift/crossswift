package dev.crossswift.androidliquidglass.components

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import dev.crossswift.androidliquidglass.core.GlassBackdrop
import dev.crossswift.androidliquidglass.core.GlassStyle
import dev.crossswift.androidliquidglass.core.rememberGlassSurface
import dev.crossswift.androidliquidglass.interaction.rememberSelectionDrag

/** A floating bar with equal-width tabs. The caller supplies icons and text. */
@Composable
fun LiquidGlassTabBar(
    backdrop: GlassBackdrop,
    count: Int,
    selected: Int,
    style: GlassStyle,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    label: @Composable (index: Int, highlighted: Boolean) -> Unit,
) {
    if (count <= 0) return
    val motion = rememberSelectionDrag(count, selected, enabled, onSelect)
    val glass = rememberGlassSurface(backdrop, style, motion.lift)
    GlassSelectionRow(modifier, count, selected, enabled, style.shape, 5.dp, 8.dp, motion, glass, onSelect, label)
}
