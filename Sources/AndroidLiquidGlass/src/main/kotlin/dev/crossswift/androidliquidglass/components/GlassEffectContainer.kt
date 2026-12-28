package dev.crossswift.androidliquidglass.components

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.shape.GenericShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathOperation
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import dev.crossswift.androidliquidglass.core.GlassBackdrop
import dev.crossswift.androidliquidglass.core.GlassStyle
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Geometry is in logical points, relative to the same parent for every surface. */
data class GlassItem(
    val id: String, val union: String?, val frame: Rect, val radius: Float,
    val spacing: Float, val transition: String, val tint: Color?, val clear: Boolean,
    val prominent: Boolean, val interactive: Boolean, val pressed: Boolean,
)

private fun Rect.distance(other: Rect): Float = hypot(
    max(0f, max(other.left - right, left - other.right)),
    max(0f, max(other.top - bottom, top - other.bottom)),
)

private fun Rect.enclosing(other: Rect) = Rect(
    min(left, other.left), min(top, other.top), max(right, other.right), max(bottom, other.bottom),
)

/** Keep disjoint islands independent. Explicit unions always share one silhouette. */
internal fun glassIslands(items: List<GlassItem>): List<List<GlassItem>> {
    val islands = mutableListOf<MutableList<GlassItem>>()
    for (item in items) {
        val joined = mutableListOf(item)
        val iterator = islands.iterator()
        while (iterator.hasNext()) {
            val group = iterator.next()
            if (group.any {
                (item.union != null && it.union == item.union) ||
                    it.frame.distance(item.frame) <= max(item.spacing, it.spacing)
            }) {
                joined.addAll(group)
                iterator.remove()
            }
        }
        islands.add(joined)
    }
    return islands
}

@Composable
private fun animatedItem(item: GlassItem): GlassItem {
    if (item.transition != "matchedGeometry") return item
    @Composable fun position(value: Float) =
        animateFloatAsState(value, spring(0.85f, 440f), label = "matchedGlass").value
    val f = item.frame
    return item.copy(frame = Rect(position(f.left), position(f.top), position(f.right), position(f.bottom)),
        radius = position(item.radius))
}

// A continuous neck joins nearby outlines. Use path union to remove all internal edges.
private fun fusedOutline(items: List<GlassItem>, bounds: Rect, density: Float): GenericShape {
    val parts = items.map { item ->
        val rect = item.frame.translate(-bounds.topLeft)
        val r = item.radius.coerceIn(0f, rect.minDimension / 2f)
        RoundRect(Rect(rect.topLeft * density, rect.size * density), CornerRadius(r * density))
    }
    val path = Path()
    fun merge(other: Path) { path.op(path, other, PathOperation.Union) }
    parts.forEach { part -> merge(Path().apply { addRoundRect(part) }) }
    for (i in parts.indices) for (j in 0 until i) {
        val a = items[i]
        val b = items[j]
        val space = max(a.spacing, b.spacing).coerceAtLeast(1f)
        val gap = a.frame.distance(b.frame)
        val explicit = a.union != null && a.union == b.union
        if (!explicit && gap > space) continue
        val start = (a.frame.center - bounds.topLeft) * density
        val end = (b.frame.center - bounds.topLeft) * density
        val delta = end - start
        val length = delta.getDistance()
        if (length < 1f) continue
        val half = min(a.frame.minDimension, b.frame.minDimension) * density * 0.47f
        val normal = androidx.compose.ui.geometry.Offset(-delta.y, delta.x) * (half / length)
        val neck = normal * if (explicit) 1f else (1f - gap / space).coerceIn(0f, 1f)
        val mid = (start + end) / 2f
        merge(Path().apply {
            val p = start + normal
            val q = end + normal
            val r = end - normal
            val s = start - normal
            moveTo(p.x, p.y)
            cubicTo((mid+neck).x, (mid+neck).y, (mid+neck).x, (mid+neck).y, q.x, q.y)
            lineTo(r.x, r.y)
            cubicTo((mid-neck).x, (mid-neck).y, (mid-neck).x, (mid-neck).y, s.x, s.y)
            close()
        })
    }
    return GenericShape { _, _ -> addPath(path) }
}

@Composable
fun LiquidGlassEffectContainer(
    items: List<GlassItem>, backdrop: GlassBackdrop?, dark: Boolean, touch: GlassTouch,
    modifier: Modifier = Modifier,
) {
    if (items.isEmpty()) return
    val density = LocalDensity.current.density
    val animated = items.map { item -> key(item.id) { animatedItem(item) } }
    val origin = items.first().frame.topLeft
    // Keep only the departing glass until its animation finishes. The host
    // removes its label and hit area immediately.
    val retained = remember { mutableStateMapOf<String, GlassItem>() }
    val present = items.mapTo(mutableSetOf()) { it.id }
    val leaving = retained.values.filter { it.id !in present }.map { listOf(it) }
    SideEffect {
        for (item in items) {
            if (item.transition == "materialize") retained[item.id] = item
            else retained.remove(item.id)
        }
    }
    Box(modifier) {
        for (island in glassIslands(animated) + leaving) key(island.first().id) {
            val item = island.first()
            val bounds = island.map { it.frame }.reduce(Rect::enclosing)
            val shape = remember(island, density) {
                if (island.size == 1) RoundedCornerShape(item.radius.dp)
                else fusedOutline(island, bounds, density)
            }
            var visible by remember { mutableStateOf(item.transition != "materialize") }
            LaunchedEffect(Unit) { visible = true }
            val exiting = item.id !in present
            val scale by animateFloatAsState(
                if (visible && !exiting) 1f else 0f, spring(0.76f, 460f), label = "materialize",
            )
            LaunchedEffect(exiting, scale == 0f) {
                if (exiting && scale == 0f) retained.remove(item.id)
            }
            val material = liquidGlassMaterial(backdrop, GlassStyle(dark, shape = shape),
                item.tint, item.clear, item.prominent, touch.takeIf { island.any { it.interactive } },
                island.any { it.pressed })
            Box(Modifier.layout { measurable, constraints ->
                val child = measurable.measure(Constraints.fixed(
                    (bounds.width * density).roundToInt().coerceAtLeast(1),
                    (bounds.height * density).roundToInt().coerceAtLeast(1),
                ))
                layout(constraints.maxWidth, constraints.maxHeight) {
                    child.place(((bounds.left - origin.x) * density).roundToInt(),
                        ((bounds.top - origin.y) * density).roundToInt())
                }
            }.graphicsLayer {
                scaleX = 0.65f + 0.35f * scale
                scaleY = scaleX
                alpha = scale.coerceIn(0f, 1f)
            }.then(if (island.size > 1) Modifier.clip(shape).then(material)
                .border(0.7.dp, Color.White.copy(alpha = if (dark) 0.28f else 0.7f), shape)
                else material))
        }
    }
}
