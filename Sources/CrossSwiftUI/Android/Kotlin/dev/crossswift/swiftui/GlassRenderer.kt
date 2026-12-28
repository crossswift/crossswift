package dev.crossswift.swiftui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.geometry.Rect
import org.json.JSONObject

internal val LocalGlassSource = staticCompositionLocalOf<GlassPage?> { null }
// Sample this layer only inside a separate Android window.
internal val LocalWindowSource = staticCompositionLocalOf<GlassPage?> { null }

internal data class GlassRegion(
    val key: String, val container: String?, val union: String?, val frame: Rect,
    val radius: Float, val spacing: Float, val transition: String,
    val tint: Color?, val clear: Boolean, val prominent: Boolean, val interactive: Boolean, val pressed: Boolean,
) {
    companion object {
        fun decode(node: JSONObject, key: String): GlassRegion? {
            val info = node.optJSONObject("glass") ?: return null
            val x = node.optDouble("x", 0.0).toFloat()
            val y = node.optDouble("y", 0.0).toFloat()
            fun field(name: String) = info.optString(name).takeIf { it.isNotEmpty() && it != "null" }
            return GlassRegion(
                field("identity") ?: key, field("container"), field("union"),
                Rect(x, y, x + node.optDouble("width", 0.0).toFloat(), y + node.optDouble("height", 0.0).toFloat()),
                node.optDouble("cornerRadius", 0.0).toFloat(), info.optDouble("spacing", 0.0).toFloat(),
                info.optString("transition"), if (info.has("tint")) Color(info.getLong("tint").toInt()) else null,
                info.optBoolean("clear"), info.optBoolean("prominent"),
                info.optBoolean("interactive"), info.optBoolean("pressed"),
            )
        }
    }
}

@Composable
internal fun controlMaterial(
    shape: Shape, dark: Boolean, tint: Color? = null, prominent: Boolean = false,
    interactive: Boolean = false, source: GlassPage? = LocalGlassSource.current,
): Modifier? = LocalGlassRenderer.current?.surface(source, shape, dark, tint, prominent, interactive)

internal val LocalGlassRenderer = staticCompositionLocalOf<GlassRenderer?> { null }

/** The generated app supplies the optional controls once, at the host root. */
internal interface GlassRenderer {
    val input: Modifier

    @Composable
    fun surface(source: GlassPage?, shape: Shape, dark: Boolean, tint: Color?,
                prominent: Boolean, interactive: Boolean): Modifier

    @Composable
    fun Effects(regions: List<GlassRegion>, source: GlassPage?, dark: Boolean, modifier: Modifier)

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

/** Only sibling controls and separate windows may sample a captured layer. */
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
