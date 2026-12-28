package dev.crossswift.swiftui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import dev.crossswift.androidliquidglass.components.GlassItem
import dev.crossswift.androidliquidglass.components.GlassTouch
import dev.crossswift.androidliquidglass.components.LiquidGlassEffectContainer
import dev.crossswift.androidliquidglass.components.liquidGlassMaterial
import dev.crossswift.androidliquidglass.components.LiquidGlassSegmentedControl
import dev.crossswift.androidliquidglass.components.LiquidGlassSlider
import dev.crossswift.androidliquidglass.components.LiquidGlassTabBar
import dev.crossswift.androidliquidglass.components.LiquidGlassToggle
import dev.crossswift.androidliquidglass.components.liquidGlassNavigationSurface
import dev.crossswift.androidliquidglass.liquidGlassSupported
import dev.crossswift.androidliquidglass.core.GlassBackdrop as PageBackdrop
import dev.crossswift.androidliquidglass.core.GlassStyle
import dev.crossswift.androidliquidglass.rememberGlassBackdrop

// Compiled in the generated app, outside the standalone Android library.
@Composable
internal fun rememberAndroidGlassRenderer(): GlassRenderer? =
    if (liquidGlassSupported()) remember { AndroidGlassRenderer() } else null

private class AndroidGlassRenderer : GlassRenderer {
    private val touch = GlassTouch()
    override val input = touch.observer

    @Composable
    override fun surface(source: GlassPage?, shape: Shape, dark: Boolean, tint: Color?,
                         prominent: Boolean, interactive: Boolean): Modifier =
        liquidGlassMaterial((source as? AndroidGlassPage)?.page, GlassStyle(dark, shape = shape),
            tint = tint, prominent = prominent, touch = touch.takeIf { interactive })

    @Composable
    override fun Effects(regions: List<GlassRegion>, source: GlassPage?, dark: Boolean, modifier: Modifier) {
        val items = remember(regions) {
            regions.map { GlassItem(it.key, it.union, it.frame, it.radius, it.spacing, it.transition,
                it.tint, it.clear, it.prominent, it.interactive, it.pressed) }
        }
        LiquidGlassEffectContainer(items, (source as? AndroidGlassPage)?.page, dark, touch, modifier)
    }

    @Composable
    override fun rememberPage(): GlassPage? {
        val page = rememberGlassBackdrop() ?: return null
        return remember(page) { AndroidGlassPage(page) }
    }

    @Composable
    override fun Toggle(
        checked: Boolean, enabled: Boolean, tint: Color, dark: Boolean,
        modifier: Modifier, onCheckedChange: (Boolean) -> Unit,
    ) = LiquidGlassToggle(checked, onCheckedChange, tint, dark, modifier, enabled)

    @Composable
    override fun SegmentedControl(
        count: Int, selected: Int, enabled: Boolean, dark: Boolean, modifier: Modifier,
        onSelect: (Int) -> Unit, label: @Composable (Int, Boolean) -> Unit,
    ) = LiquidGlassSegmentedControl(count, selected, dark, onSelect, modifier, enabled, label)

    @Composable
    override fun Slider(
        value: Double, minValue: Double, maxValue: Double, stepValue: Double,
        enabled: Boolean, tint: Color, dark: Boolean,
        modifier: Modifier, onValueChange: (Double, Boolean) -> Unit,
    ) = LiquidGlassSlider(value, onValueChange, minValue, maxValue, stepValue, tint, dark, modifier, enabled)
}

private class AndroidGlassPage(val page: PageBackdrop) : GlassPage {
    override val source = page.source

    @Composable
    override fun navigationSurface(dark: Boolean, shape: Shape) =
        liquidGlassNavigationSurface(page, GlassStyle(dark, shape = shape))

    @Composable
    override fun TabBar(
        count: Int,
        selected: Int,
        dark: Boolean,
        enabled: Boolean,
        onSelect: (Int) -> Unit,
        label: @Composable (Int, Boolean) -> Unit,
    ) {
        LiquidGlassTabBar(page, count, selected, GlassStyle(dark), onSelect, enabled = enabled, label = label)
    }
}
