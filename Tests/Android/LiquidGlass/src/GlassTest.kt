package dev.crossswift.androidliquidglass.components

import androidx.compose.ui.geometry.Rect
import dev.crossswift.androidliquidglass.supportsGlass
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class GlassTest {
    private fun lens(x: Float, y: Float = 0f, union: String? = null) =
        GlassItem("$x/$y", union, Rect(x, y, x + 20f, y + 20f), 10f, 8f,
            "matchedGeometry", null, false, false, false, false)

    @Test fun fallback() {
        for (api in 23..37) {
            assertFalse(supportsGlass(api, false))
            assertEquals(api >= 33, supportsGlass(api, true))
        }
    }

    @Test fun spacingUsesDistanceBetweenEdges() {
        assertTrue(glassIslands(emptyList()).isEmpty())
        assertEquals(1, glassIslands(listOf(lens(0f), lens(28f))).size)
        assertEquals(2, glassIslands(listOf(lens(0f), lens(28.1f))).size)
        assertEquals(2, glassIslands(listOf(lens(0f), lens(26f, 26f))).size)
    }

    @Test fun bridgeJoinsBothNeighbours() {
        val items = listOf(lens(0f), lens(54f), lens(27f))
        assertEquals(items.toSet(), glassIslands(items).single().toSet())
        assertEquals(items.toSet(), glassIslands(items.reversed()).single().toSet())
    }

    @Test fun unionIgnoresDistanceAndKeepsUnrelatedItemsSeparate() {
        val first = lens(0f, union = "group")
        val last = lens(200f, union = "group")
        val middle = lens(100f, union = "other")
        val result = glassIslands(listOf(first, middle, last))
        assertEquals(setOf(setOf(first, last), setOf(middle)), result.map { it.toSet() }.toSet())
    }
}
