package dev.crossswift.swiftui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape

internal val LocalGlassRenderer = staticCompositionLocalOf<GlassRenderer?> { null }
internal val LocalNavigationGlass = staticCompositionLocalOf<GlassPage?> { null }

/** The generated app supplies the optional controls once, at the host root. */
internal interface GlassRenderer {
    @Composable
    fun rememberPage(): GlassPage?

    @Composable
    fun Toggle(
        checked: Boolean, enabled: Boolean, tint: Color, dark: Boolean,
        modifier: Modifier, onCheckedChange: (Boolean) -> Unit,
    )

    @Composable
    fun SegmentedControl(
        count: Int, selected: Int, enabled: Boolean, dark: Boolean, modifier: Modifier,
        onSelect: (Int) -> Unit, label: @Composable (Int, Boolean) -> Unit,
    )

    @Composable
    fun Slider(
        value: Double, minValue: Double, maxValue: Double, stepValue: Double,
        enabled: Boolean, tint: Color, dark: Boolean,
        modifier: Modifier, onValueChange: (Double, Boolean) -> Unit,
    )
}

/** Only sibling navigation controls may sample a page's source. */
internal interface GlassPage {
    val source: Modifier

    @Composable
    fun navigationSurface(dark: Boolean, shape: Shape): Modifier

    @Composable
    fun TabBar(
        count: Int,
        selected: Int,
        dark: Boolean,
        enabled: Boolean,
        onSelect: (Int) -> Unit,
        label: @Composable (Int, Boolean) -> Unit,
    )
}
