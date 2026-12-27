package dev.crossswift.androidliquidglass.components

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.toggleable
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import dev.crossswift.androidliquidglass.core.GlassTrack
import io.github.neoruaa.glasmio.glass.NativeControlLensStyle

@Composable
fun LiquidGlassToggle(
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    tint: Color,
    dark: Boolean,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
) {
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val interactions = remember { MutableInteractionSource() }
    val pressed by interactions.collectIsPressedAsState()
    val commit by rememberUpdatedState(onCheckedChange)
    val current by rememberUpdatedState(checked)
    var drag by remember(enabled, rtl) { mutableStateOf<Float?>(null) }
    val position by animateFloatAsState(
        drag ?: if (checked) 1f else 0f,
        spring(dampingRatio = 0.78f, stiffness = if (drag != null) 2400f else 480f),
        label = "switchPosition",
    )
    val input = if (!enabled) {
        Modifier.alpha(0.42f).semantics {
            role = Role.Switch
            toggleableState = ToggleableState(checked)
            disabled()
        }
    } else {
        Modifier.toggleable(checked, interactions, null, role = Role.Switch, onValueChange = onCheckedChange)
            .pointerInput(rtl) {
                fun positionAt(x: Float): Float {
                    val distance = (x - size.width / 2f) / (size.width - 40.dp.toPx()).coerceAtLeast(1f)
                    return (0.5f + if (rtl) -distance else distance).coerceIn(0f, 1f)
                }
                detectHorizontalDragGestures(
                    onDragStart = { drag = positionAt(it.x) },
                    onHorizontalDrag = { change, _ -> drag = positionAt(change.position.x) },
                    onDragCancel = { drag = null },
                    onDragEnd = {
                        val next = (drag ?: return@detectHorizontalDragGestures) >= 0.5f
                        drag = null
                        if (next != current) commit(next)
                    },
                )
            }
    }
    val off = if (dark) Color(0x5C787880) else Color(0x33787880)
    Box(modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        GlassTrack(
            Modifier.size(62.dp, 28.dp).then(input),
            NativeControlLensStyle.SwitchThumb, dark, tint, pressed || drag != null, position,
        ) {
            drawRoundRect(lerp(off, tint, position.coerceIn(0f, 1f)), cornerRadius = CornerRadius(size.height / 2))
        }
    }
}
