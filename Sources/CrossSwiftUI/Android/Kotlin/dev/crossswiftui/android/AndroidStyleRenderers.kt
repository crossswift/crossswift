package dev.crossswiftui.android

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDefaults
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedCard
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.TimePickerDefaults
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupProperties
import java.text.DateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

/** Visual presentation style for the Android compatibility layer. */
enum class AndroidUIStyle {
    /** Native Android Jetpack Compose Material 3 controls and aesthetics. */
    ANDROID_NATIVE,
    /** Authentic iOS 27 / UIKit Liquid Glass controls and aesthetics. */
    IOS,
}

data class AlertActionItem(
    val title: String,
    val role: String,
    val enabled: Boolean,
    val actionId: Long = 0L,
)

// MARK: - Dynamic Material 3 Theme Derivation

internal fun contrastOn(background: Color): Color =
    if (background.luminance() > 0.42f) Color(0xFF111318) else Color.White

private fun readableAccentInk(accent: Color, dark: Boolean): Color =
    if (dark) {
        if (accent.luminance() >= 0.34f) accent else lerp(accent, Color.White, 0.48f)
    } else {
        if (accent.luminance() <= 0.36f) accent else lerp(accent, Color(0xFF111318), 0.45f)
    }

internal fun buildCrossSwiftMaterialColorScheme(
    dark: Boolean,
    accent: Color?,
    surface: Color?,
): ColorScheme {
    val base = if (dark) darkColorScheme() else lightColorScheme()
    if (accent == null && surface == null) return base

    val bg = surface ?: base.background
    val primary = accent ?: base.primary
    val onPrimary = contrastOn(primary)
    val primaryContainer = if (dark) lerp(bg, primary, 0.22f) else lerp(bg, primary, 0.14f)
    val onPrimaryContainer = readableAccentInk(primary, dark)
    val secondaryContainer = if (dark) lerp(bg, primary, 0.20f) else lerp(bg, primary, 0.13f)
    val onSecondaryContainer = readableAccentInk(primary, dark)

    return if (dark) {
        val surfaceContainerLowest = lerp(bg, Color.Black, 0.22f)
        val surfaceContainerLow = lerp(bg, Color.White, 0.055f)
        val surfaceContainer = lerp(bg, Color.White, 0.085f)
        val surfaceContainerHigh = lerp(bg, Color.White, 0.12f)
        val surfaceContainerHighest = lerp(bg, Color.White, 0.16f)
        darkColorScheme(
            primary = primary,
            onPrimary = onPrimary,
            primaryContainer = primaryContainer,
            onPrimaryContainer = onPrimaryContainer,
            secondary = primary,
            onSecondary = onPrimary,
            secondaryContainer = secondaryContainer,
            onSecondaryContainer = onSecondaryContainer,
            tertiary = primary,
            onTertiary = onPrimary,
            background = bg,
            onBackground = Color(0xFFF3F4F6),
            surface = bg,
            onSurface = Color(0xFFF3F4F6),
            surfaceVariant = surfaceContainerHigh,
            onSurfaceVariant = Color(0xFFA1A7B3),
            surfaceContainerLowest = surfaceContainerLowest,
            surfaceContainerLow = surfaceContainerLow,
            surfaceContainer = surfaceContainer,
            surfaceContainerHigh = surfaceContainerHigh,
            surfaceContainerHighest = surfaceContainerHighest,
            outline = lerp(bg, Color.White, 0.34f),
            outlineVariant = lerp(bg, Color.White, 0.14f),
            error = Color(0xFFF87171),
            onError = Color(0xFF1F0909),
            errorContainer = Color(0xFF5C1D1D),
            onErrorContainer = Color(0xFFFECACA),
        )
    } else {
        val isPureWhite = bg == Color.White
        val surfaceContainerLowest = Color.White
        val surfaceContainerLow = if (isPureWhite) Color(0xFFF7F7F9) else Color.White
        val surfaceContainer = if (isPureWhite) Color(0xFFF3F4F6) else lerp(bg, Color.Black, 0.032f)
        val surfaceContainerHigh = if (isPureWhite) Color(0xFFECEEF1) else lerp(bg, Color.Black, 0.055f)
        val surfaceContainerHighest = if (isPureWhite) Color(0xFFE4E6EB) else lerp(bg, Color.Black, 0.085f)
        lightColorScheme(
            primary = primary,
            onPrimary = onPrimary,
            primaryContainer = primaryContainer,
            onPrimaryContainer = onPrimaryContainer,
            secondary = primary,
            onSecondary = onPrimary,
            secondaryContainer = secondaryContainer,
            onSecondaryContainer = onSecondaryContainer,
            tertiary = primary,
            onTertiary = onPrimary,
            background = bg,
            onBackground = Color(0xFF14161A),
            surface = bg,
            onSurface = Color(0xFF14161A),
            surfaceVariant = surfaceContainerHigh,
            onSurfaceVariant = Color(0xFF525866),
            surfaceContainerLowest = surfaceContainerLowest,
            surfaceContainerLow = surfaceContainerLow,
            surfaceContainer = surfaceContainer,
            surfaceContainerHigh = surfaceContainerHigh,
            surfaceContainerHighest = surfaceContainerHighest,
            outline = lerp(bg, Color.Black, 0.32f),
            outlineVariant = lerp(bg, Color.Black, 0.12f),
            error = Color(0xFFDC2626),
            onError = Color.White,
            errorContainer = Color(0xFFFEE2E2),
            onErrorContainer = Color(0xFF7F1D1D),
        )
    }
}

private object Ios27Palette {
    val SystemBlue = Color(0xFF007AFF)
    val SystemGreen = Color(0xFF34C759)
    val SystemRed = Color(0xFFFF3B30)
    val DisabledGray = Color(0xFF8E8E93)
    val FillTertiaryLight = Color(0x1F767680)
    val FillTertiaryDark = Color(0x3D767680)
    val TrackOffLight = Color(0x33787880)
    val TrackOffDark = Color(0x5C787880)
    val GlassSurfaceLight = Color(0xE8FFFFFF)
    val GlassSurfaceDark = Color(0xD82C2C2E)
    val AlertSurfaceLight = Color(0xF5F7F7FA)
    val AlertSurfaceDark = Color(0xF2242428)
    val AlertButtonLight = Color(0x14000000)
    val AlertButtonDark = Color(0x1FFFFFFF)

    fun specularRimBrush(dark: Boolean): Brush = Brush.verticalGradient(
        colors = if (dark) {
            listOf(Color.White.copy(alpha = 0.34f), Color.White.copy(alpha = 0.08f))
        } else {
            listOf(Color.White.copy(alpha = 0.92f), Color.White.copy(alpha = 0.24f))
        },
    )
}

private fun Modifier.ios27LiquidGlass(
    shape: Shape,
    dark: Boolean,
    elevation: Dp = 8.dp,
    fillOverride: Color? = null,
): Modifier {
    val fill = fillOverride ?: if (dark) Ios27Palette.GlassSurfaceDark else Ios27Palette.GlassSurfaceLight
    return this
        .shadow(
            elevation = elevation,
            shape = shape,
            ambientColor = Color.Black.copy(alpha = if (dark) 0.50f else 0.14f),
            spotColor = Color.Black.copy(alpha = if (dark) 0.55f else 0.16f),
        )
        .clip(shape)
        .background(fill)
        .border(width = 0.85.dp, brush = Ios27Palette.specularRimBrush(dark), shape = shape)
}

// MARK: - Switch / Toggle (iOS 27 Elongated Pill Thumb vs Material 3 Switch)

@Composable
internal fun RenderDualStyleSwitch(
    uiStyle: AndroidUIStyle,
    checked: Boolean,
    enabled: Boolean,
    tint: Color?,
    modifier: Modifier,
    onCheckedChange: (Boolean) -> Unit,
) {
    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            val activeTint = tint ?: MaterialTheme.colorScheme.primary
            val colors = SwitchDefaults.colors(
                checkedTrackColor = activeTint,
                checkedThumbColor = contrastOn(activeTint),
                uncheckedTrackColor = MaterialTheme.colorScheme.surfaceContainerHighest,
                uncheckedThumbColor = MaterialTheme.colorScheme.outline,
                uncheckedBorderColor = MaterialTheme.colorScheme.outline,
            )
            Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Switch(
                    checked = checked,
                    onCheckedChange = onCheckedChange,
                    enabled = enabled,
                    colors = colors,
                )
            }
        }

        AndroidUIStyle.IOS -> {
            val dark = LocalCrossSwiftDark.current
            val interactionSource = remember { MutableInteractionSource() }
            val pressed by interactionSource.collectIsPressedAsState()
            val activeColor = tint ?: Ios27Palette.SystemGreen
            val inactiveColor = if (dark) Ios27Palette.TrackOffDark else Ios27Palette.TrackOffLight
            val trackColor by animateColorAsState(
                targetValue = if (checked) activeColor else inactiveColor,
                label = "ios27SwitchTrack",
            )
            val thumbOffset by animateDpAsState(
                targetValue = if (checked) 24.dp else 2.dp,
                animationSpec = spring(dampingRatio = 0.76f, stiffness = 480f),
                label = "ios27SwitchThumb",
            )
            val thumbScaleX by animateFloatAsState(
                targetValue = if (pressed && enabled) 1.09f else 1f,
                animationSpec = spring(dampingRatio = 0.7f, stiffness = 520f),
                label = "ios27SwitchScaleX",
            )
            val thumbScaleY by animateFloatAsState(
                targetValue = if (pressed && enabled) 1.04f else 1f,
                animationSpec = spring(dampingRatio = 0.7f, stiffness = 520f),
                label = "ios27SwitchScaleY",
            )

            Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Box(
                    modifier = Modifier
                        .size(width = 62.dp, height = 28.dp)
                        .clip(CircleShape)
                        .background(trackColor.copy(alpha = if (enabled) trackColor.alpha else trackColor.alpha * 0.42f))
                        .clickable(
                            enabled = enabled,
                            interactionSource = interactionSource,
                            indication = null,
                        ) { onCheckedChange(!checked) },
                    contentAlignment = Alignment.CenterStart,
                ) {
                    // iOS 27 elongated capsule thumb (36x24dp)
                    Box(
                        modifier = Modifier
                            .offset(x = thumbOffset)
                            .size(width = 36.dp, height = 24.dp)
                            .graphicsLayer {
                                scaleX = thumbScaleX
                                scaleY = thumbScaleY
                            }
                            .shadow(
                                elevation = if (enabled) 3.dp else 0.dp,
                                shape = CircleShape,
                                ambientColor = Color.Black.copy(alpha = 0.16f),
                                spotColor = Color.Black.copy(alpha = 0.20f),
                            )
                            .clip(CircleShape)
                            .background(Color.White.copy(alpha = if (enabled) 1f else 0.88f))
                            .border(
                                width = 0.5.dp,
                                color = Color.Black.copy(alpha = 0.05f),
                                shape = CircleShape,
                            ),
                    )
                }
            }
        }
    }
}

// MARK: - Slider

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun RenderDualStyleSlider(
    uiStyle: AndroidUIStyle,
    dark: Boolean = LocalCrossSwiftDark.current,
    value: Double,
    minValue: Double,
    maxValue: Double,
    stepValue: Double,
    enabled: Boolean,
    tint: Color?,
    modifier: Modifier,
    onValueChange: (Double, Boolean) -> Unit,
) {
    val span = (maxValue - minValue).coerceAtLeast(1e-6)
    if (!enabled) {
        // Disabled sliders must not keep a pointer-input node: hidden overlays
        // (`.allowsHitTesting(false)`) were still swallowing taps on controls
        // beneath them. Render the disabled track without any gestures.
        val fraction = ((value - minValue) / span).coerceIn(0.0, 1.0).toFloat()
        val trackColor = if (uiStyle == AndroidUIStyle.IOS) {
            if (dark) Color(0x40FFFFFF) else Color(0x22787880)
        } else {
            (if (dark) Color.White else Color.Black).copy(alpha = if (dark) 0.24f else 0.16f)
        }
        val thumbColor = if (uiStyle == AndroidUIStyle.IOS) {
            Ios27Palette.DisabledGray.copy(alpha = 0.45f)
        } else {
            MaterialTheme.colorScheme.onSurface.copy(alpha = 0.38f)
        }
        Canvas(modifier = modifier.fillMaxSize()) {
            val centerY = size.height / 2f
            val inset = 18.dp.toPx()
            val startX = inset.coerceAtMost(size.width / 2f)
            val endX = (size.width - inset).coerceAtLeast(startX)
            drawLine(
                color = trackColor,
                start = Offset(startX, centerY),
                end = Offset(endX, centerY),
                strokeWidth = 4.dp.toPx(),
                cap = StrokeCap.Round,
            )
            drawCircle(
                color = thumbColor,
                radius = 9.dp.toPx(),
                center = Offset(startX + (endX - startX) * fraction, centerY),
            )
        }
        return
    }
    var localValue by remember(value) { mutableFloatStateOf(value.toFloat()) }
    var isDragging by remember { mutableStateOf(false) }
    val displayValue = if (isDragging) localValue else value.toFloat()

    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            // Dense steps still quantize in Swift's semantic callback; avoid
            // drawing hundreds of ticks on a narrow touch control.
            val stepCount = if (stepValue > 0.0) ((span / stepValue).roundToInt() - 1).coerceAtLeast(0) else 0
            val steps = if (stepCount <= 20) stepCount else 0
            val activeTint = tint ?: MaterialTheme.colorScheme.primary
            val inactiveTrack = MaterialTheme.colorScheme.surfaceContainerHighest
            val inactiveTick = MaterialTheme.colorScheme.outline.copy(alpha = 0.55f)
            val sliderColors = SliderDefaults.colors(
                thumbColor = activeTint,
                activeTrackColor = activeTint,
                inactiveTrackColor = inactiveTrack,
                activeTickColor = contrastOn(activeTint),
                inactiveTickColor = inactiveTick,
            )
            Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Slider(
                    value = displayValue.coerceIn(minValue.toFloat(), maxValue.toFloat()),
                    onValueChange = { v ->
                        isDragging = true
                        localValue = v
                        onValueChange(v.toDouble(), false)
                    },
                    onValueChangeFinished = {
                        isDragging = false
                        onValueChange(localValue.toDouble(), true)
                    },
                    valueRange = minValue.toFloat()..maxValue.toFloat(),
                    steps = steps,
                    enabled = enabled,
                    colors = sliderColors,
                    thumb = {
                        Box(
                            Modifier.size(22.dp).background(
                                if (enabled) activeTint else MaterialTheme.colorScheme.onSurface.copy(alpha = 0.38f),
                                CircleShape,
                            ),
                        )
                    },
                    track = { state ->
                        SliderDefaults.Track(
                            sliderState = state,
                            modifier = Modifier.height(4.dp),
                            enabled = enabled,
                            colors = sliderColors,
                            thumbTrackGapSize = 0.dp,
                            drawStopIndicator = null,
                        )
                    },
                    modifier = Modifier.fillMaxWidth(),
                )
            }
        }

        AndroidUIStyle.IOS -> {
            val activeColor = if (enabled) (tint ?: Ios27Palette.SystemBlue) else Ios27Palette.DisabledGray.copy(alpha = 0.45f)
            val inactiveColor = if (dark) Color(0x40FFFFFF) else Color(0x22787880)
            var trackWidthPx by remember { mutableFloatStateOf(1f) }
            val fraction = ((displayValue - minValue.toFloat()) / span.toFloat()).coerceIn(0f, 1f)
            val thumbExpand by animateFloatAsState(
                targetValue = if (isDragging && enabled) 1.09f else 1f,
                animationSpec = spring(dampingRatio = 0.72f, stiffness = 460f),
                label = "ios27SliderThumbScale",
            )

            val thumbHalfWidth = with(LocalDensity.current) { 18.dp.toPx() * thumbExpand }

            fun valueAtX(x: Float): Double {
                val endX = (trackWidthPx - thumbHalfWidth).coerceAtLeast(thumbHalfWidth + 1f)
                val f = ((x - thumbHalfWidth) / (endX - thumbHalfWidth)).coerceIn(0f, 1f)
                var raw = minValue + f * span
                if (stepValue > 0.0) {
                    raw = minValue + ((raw - minValue) / stepValue).roundToInt() * stepValue
                }
                return raw.coerceIn(minValue, maxValue)
            }

            Box(
                modifier = modifier
                    .fillMaxSize()
                    .onSizeChanged { trackWidthPx = it.width.toFloat().coerceAtLeast(1f) }
                    .pointerInput(enabled, minValue, maxValue, stepValue) {
                        if (!enabled) return@pointerInput
                        detectTapGestures { offset ->
                            val next = valueAtX(offset.x)
                            localValue = next.toFloat()
                            onValueChange(next, true)
                        }
                    }
                    .pointerInput(enabled, minValue, maxValue, stepValue) {
                        if (!enabled) return@pointerInput
                        detectHorizontalDragGestures(
                            onDragStart = { offset ->
                                isDragging = true
                                val next = valueAtX(offset.x)
                                localValue = next.toFloat()
                                onValueChange(next, false)
                            },
                            onHorizontalDrag = { change, _ ->
                                change.consume()
                                val next = valueAtX(change.position.x)
                                localValue = next.toFloat()
                                onValueChange(next, false)
                            },
                            onDragEnd = {
                                isDragging = false
                                onValueChange(localValue.toDouble(), true)
                            },
                            onDragCancel = {
                                isDragging = false
                                onValueChange(localValue.toDouble(), true)
                            },
                        )
                    },
                contentAlignment = Alignment.CenterStart,
            ) {
                Canvas(modifier = Modifier.fillMaxSize()) {
                    val thumbW = 36.dp.toPx() * thumbExpand
                    val thumbH = 22.dp.toPx() * thumbExpand
                    val halfThumbW = thumbW / 2f
                    val trackHeight = 6.dp.toPx()
                    val centerY = size.height / 2f
                    val startX = halfThumbW
                    val endX = (size.width - halfThumbW).coerceAtLeast(startX + 1f)
                    val usableW = endX - startX
                    val thumbCenterX = startX + usableW * fraction

                    // Inactive capsule track
                    drawRoundRect(
                        color = inactiveColor,
                        topLeft = Offset(startX - 4.dp.toPx(), centerY - trackHeight / 2f),
                        size = Size(usableW + 8.dp.toPx(), trackHeight),
                        cornerRadius = CornerRadius(trackHeight / 2f, trackHeight / 2f),
                    )
                    // Active capsule track
                    drawRoundRect(
                        color = activeColor,
                        topLeft = Offset(startX - 4.dp.toPx(), centerY - trackHeight / 2f),
                        size = Size((thumbCenterX - startX + 4.dp.toPx()).coerceAtLeast(0f), trackHeight),
                        cornerRadius = CornerRadius(trackHeight / 2f, trackHeight / 2f),
                    )

                    val thumbLeft = thumbCenterX - halfThumbW
                    val thumbTop = centerY - thumbH / 2f
                    val thumbCR = CornerRadius(thumbH / 2f, thumbH / 2f)

                    // Soft drop shadow
                    drawRoundRect(
                        color = Color.Black.copy(alpha = if (enabled) 0.18f else 0.08f),
                        topLeft = Offset(thumbLeft, thumbTop + 1.8.dp.toPx()),
                        size = Size(thumbW, thumbH),
                        cornerRadius = thumbCR,
                    )
                    // Elongated white Liquid Glass pill thumb
                    drawRoundRect(
                        color = if (enabled) Color.White else Color(0xFFF2F2F7),
                        topLeft = Offset(thumbLeft, thumbTop),
                        size = Size(thumbW, thumbH),
                        cornerRadius = thumbCR,
                    )
                    // Hairline specular rim
                    drawRoundRect(
                        color = Color.Black.copy(alpha = 0.06f),
                        topLeft = Offset(thumbLeft, thumbTop),
                        size = Size(thumbW, thumbH),
                        cornerRadius = thumbCR,
                        style = Stroke(width = 0.75.dp.toPx()),
                    )
                }
            }
        }
    }
}

// MARK: - Segmented Control (iOS 27 Full Capsule vs Material 3 SegmentedButtonRow)

@Composable
internal fun RenderDualStyleSegmentedControl(
    uiStyle: AndroidUIStyle,
    items: List<String>,
    selectedIndex: Int,
    enabled: Boolean,
    tint: Color? = null,
    modifier: Modifier,
    onSelect: (Int) -> Unit,
) {
    if (items.isEmpty()) return
    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            val dark = LocalCrossSwiftDark.current
            val activeBg = if (tint != null) {
                lerp(MaterialTheme.colorScheme.surface, tint, if (dark) 0.24f else 0.15f)
            } else {
                MaterialTheme.colorScheme.secondaryContainer
            }
            val activeFg = if (tint != null) {
                readableAccentInk(tint, dark)
            } else {
                MaterialTheme.colorScheme.onSecondaryContainer
            }
            val segColors = SegmentedButtonDefaults.colors(
                activeContainerColor = activeBg,
                activeContentColor = activeFg,
                activeBorderColor = MaterialTheme.colorScheme.outline,
                inactiveContainerColor = Color.Transparent,
                inactiveContentColor = MaterialTheme.colorScheme.onSurface,
                inactiveBorderColor = MaterialTheme.colorScheme.outlineVariant,
            )
            Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
                    items.forEachIndexed { index, label ->
                        SegmentedButton(
                            selected = index == selectedIndex,
                            onClick = { if (enabled) onSelect(index) },
                            enabled = enabled,
                            colors = segColors,
                            shape = SegmentedButtonDefaults.itemShape(index = index, count = items.size),
                            icon = {},
                        ) {
                            Text(
                                text = label,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                fontSize = 13.sp,
                                fontWeight = if (index == selectedIndex) FontWeight.SemiBold else FontWeight.Medium,
                            )
                        }
                    }
                }
            }
        }

        AndroidUIStyle.IOS -> {
            val dark = LocalCrossSwiftDark.current
            val trackBg = if (dark) Ios27Palette.FillTertiaryDark else Ios27Palette.FillTertiaryLight
            val thumbBg = if (dark) Color(0xFF636366) else Color.White
            val textColor = if (dark) Color.White else Color.Black
            val dividerColor = if (dark) Color(0x33FFFFFF) else Color(0x20000000)

            Row(
                modifier = modifier
                    .fillMaxSize()
                    .clip(CircleShape)
                    .background(trackBg)
                    .padding(3.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                items.forEachIndexed { index, label ->
                    val selected = index == selectedIndex
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .then(
                                if (selected) {
                                    Modifier
                                        .shadow(
                                            elevation = 3.dp,
                                            shape = CircleShape,
                                            ambientColor = Color.Black.copy(alpha = 0.12f),
                                            spotColor = Color.Black.copy(alpha = 0.16f),
                                        )
                                        .clip(CircleShape)
                                        .background(thumbBg)
                                        .border(0.6.dp, Ios27Palette.specularRimBrush(dark), CircleShape)
                                } else {
                                    Modifier.clip(CircleShape)
                                }
                            )
                            .clickable(enabled = enabled) { onSelect(index) },
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            text = label,
                            color = textColor.copy(alpha = if (enabled) 1f else 0.4f),
                            fontSize = 14.sp,
                            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(horizontal = 8.dp),
                        )
                    }
                    if (index < items.lastIndex && index != selectedIndex && index + 1 != selectedIndex) {
                        Box(
                            modifier = Modifier
                                .width(1.dp)
                                .height(16.dp)
                                .background(dividerColor),
                        )
                    }
                }
            }
        }
    }
}

// MARK: - Stepper (iOS 27 Full Capsule vs Material 3 Segmented Tonal Pair)

@Composable
internal fun RenderDualStyleStepper(
    uiStyle: AndroidUIStyle,
    enabled: Boolean,
    tint: Color? = null,
    modifier: Modifier,
    onStep: (Int) -> Unit,
) {
    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            val dark = LocalCrossSwiftDark.current
            val containerColor = if (tint != null) {
                lerp(MaterialTheme.colorScheme.surface, tint, if (dark) 0.22f else 0.14f)
            } else {
                MaterialTheme.colorScheme.secondaryContainer
            }
            val contentColor = if (tint != null) {
                readableAccentInk(tint, dark)
            } else {
                MaterialTheme.colorScheme.onSecondaryContainer
            }
            val stepperColors = IconButtonDefaults.filledTonalIconButtonColors(
                containerColor = containerColor,
                contentColor = contentColor,
            )
            val leftShape = RoundedCornerShape(
                topStart = 18.dp,
                bottomStart = 18.dp,
                topEnd = 4.dp,
                bottomEnd = 4.dp,
            )
            val rightShape = RoundedCornerShape(
                topStart = 4.dp,
                bottomStart = 4.dp,
                topEnd = 18.dp,
                bottomEnd = 18.dp,
            )
            Row(
                modifier = modifier.fillMaxSize(),
                horizontalArrangement = Arrangement.spacedBy(2.dp, Alignment.End),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                FilledTonalIconButton(
                    onClick = { onStep(-1) },
                    enabled = enabled,
                    shape = leftShape,
                    colors = stepperColors,
                    modifier = Modifier
                        .size(width = 46.dp, height = 34.dp)
                        .semantics { contentDescription = "Decrement" },
                ) {
                    DrawMinusIcon(color = if (enabled) contentColor else contentColor.copy(alpha = 0.38f))
                }
                FilledTonalIconButton(
                    onClick = { onStep(1) },
                    enabled = enabled,
                    shape = rightShape,
                    colors = stepperColors,
                    modifier = Modifier
                        .size(width = 46.dp, height = 34.dp)
                        .semantics { contentDescription = "Increment" },
                ) {
                    DrawPlusIcon(color = if (enabled) contentColor else contentColor.copy(alpha = 0.38f))
                }
            }
        }

        AndroidUIStyle.IOS -> {
            val dark = LocalCrossSwiftDark.current
            val bg = if (dark) Ios27Palette.FillTertiaryDark else Ios27Palette.FillTertiaryLight
            val fg = (if (dark) Color.White else Color.Black).copy(alpha = if (enabled) 1f else 0.35f)
            val div = if (dark) Color(0x33FFFFFF) else Color(0x22000000)

            Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.CenterEnd) {
                Row(
                    modifier = Modifier
                        .size(width = 96.dp, height = 34.dp)
                        .clip(CircleShape)
                        .background(bg)
                        .border(0.6.dp, Ios27Palette.specularRimBrush(dark), CircleShape),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .clickable(enabled = enabled) { onStep(-1) },
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("−", color = fg, fontSize = 20.sp, fontWeight = FontWeight.Normal)
                    }
                    Box(modifier = Modifier.width(1.dp).height(18.dp).background(div))
                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight()
                            .clickable(enabled = enabled) { onStep(1) },
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("+", color = fg, fontSize = 20.sp, fontWeight = FontWeight.Normal)
                    }
                }
            }
        }
    }
}

// MARK: - Semantic Button (iOS 27 Full Capsule + Press Flex vs Material 3 Buttons)

@Composable
internal fun RenderDualStyleButton(
    uiStyle: AndroidUIStyle,
    title: String,
    styleName: String,
    role: String,
    tint: Color?,
    textColorOverride: Color,
    textStyle: TextStyle,
    enabled: Boolean,
    modifier: Modifier,
    onClick: () -> Unit,
) {
    val isDestructive = role == "destructive"
    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            val dark = LocalCrossSwiftDark.current
            val accent = when {
                isDestructive -> MaterialTheme.colorScheme.error
                tint != null -> tint
                else -> MaterialTheme.colorScheme.primary
            }
            val accentInk = when {
                isDestructive -> MaterialTheme.colorScheme.error
                tint != null -> readableAccentInk(tint, dark)
                else -> readableAccentInk(MaterialTheme.colorScheme.primary, dark)
            }
            when (styleName) {
                "borderedProminent", "filled" -> {
                    Button(
                        onClick = onClick,
                        enabled = enabled,
                        modifier = modifier.fillMaxSize(),
                        colors = ButtonDefaults.buttonColors(
                            containerColor = accent,
                            contentColor = contrastOn(accent),
                        ),
                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 0.dp),
                    ) {
                        Text(title, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }

                "bordered", "gray", "tinted" -> {
                    val tonalBg = when {
                        isDestructive -> MaterialTheme.colorScheme.errorContainer
                        tint != null -> lerp(MaterialTheme.colorScheme.surface, tint, if (dark) 0.22f else 0.14f)
                        else -> MaterialTheme.colorScheme.secondaryContainer
                    }
                    val tonalFg = when {
                        isDestructive -> MaterialTheme.colorScheme.onErrorContainer
                        tint != null -> readableAccentInk(tint, dark)
                        else -> MaterialTheme.colorScheme.onSecondaryContainer
                    }
                    FilledTonalButton(
                        onClick = onClick,
                        enabled = enabled,
                        modifier = modifier.fillMaxSize(),
                        colors = ButtonDefaults.filledTonalButtonColors(
                            containerColor = tonalBg,
                            contentColor = tonalFg,
                        ),
                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 0.dp),
                    ) {
                        Text(
                            title,
                            fontSize = 14.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }

                "borderless", "link", "plain" -> {
                    val labelColor = if (textColorOverride != Color.Unspecified && !isDestructive) {
                        textColorOverride
                    } else {
                        accentInk
                    }
                    TextButton(
                        onClick = onClick,
                        enabled = enabled,
                        modifier = modifier.fillMaxSize(),
                        colors = ButtonDefaults.textButtonColors(contentColor = labelColor),
                        contentPadding = PaddingValues(horizontal = 8.dp, vertical = 0.dp),
                    ) {
                        Text(title, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }

                else -> {
                    OutlinedButton(
                        onClick = onClick,
                        enabled = enabled,
                        modifier = modifier.fillMaxSize(),
                        colors = ButtonDefaults.outlinedButtonColors(contentColor = accentInk),
                        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                        contentPadding = PaddingValues(horizontal = 12.dp, vertical = 0.dp),
                    ) {
                        Text(title, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
        }

        AndroidUIStyle.IOS -> {
            val dark = LocalCrossSwiftDark.current
            val interactionSource = remember { MutableInteractionSource() }
            val pressed by interactionSource.collectIsPressedAsState()
            val pressScale by animateFloatAsState(
                targetValue = if (pressed && enabled) 0.96f else 1f,
                animationSpec = spring(dampingRatio = 0.72f, stiffness = 500f),
                label = "ios27ButtonPress",
            )
            val accent = when {
                isDestructive -> Ios27Palette.SystemRed
                tint != null -> tint
                else -> Ios27Palette.SystemBlue
            }
            val isBorderless = styleName == "borderless" || styleName == "link" || styleName == "plain"
            val isFilled = styleName == "borderedProminent" || styleName == "filled"
            val isTinted = styleName == "tinted" || (styleName == "bordered" && tint != null && !isDestructive)

            val (bgColor, fgColor) = when {
                isFilled -> accent to Color.White
                isTinted -> accent.copy(alpha = 0.16f) to accent
                isBorderless -> Color.Transparent to (
                    if (textColorOverride != Color.Unspecified && !isDestructive) textColorOverride else accent
                )
                else -> (if (dark) Ios27Palette.FillTertiaryDark else Ios27Palette.FillTertiaryLight) to accent
            }
            val effectiveBg = bgColor.copy(alpha = if (enabled) bgColor.alpha else bgColor.alpha * 0.45f)
            val effectiveFg = fgColor.copy(alpha = if (enabled) 1f else 0.42f)

            Box(
                modifier = modifier
                    .fillMaxSize()
                    .graphicsLayer {
                        scaleX = pressScale
                        scaleY = pressScale
                    }
                    .clip(CircleShape)
                    .background(effectiveBg)
                    .then(
                        if (!isBorderless && enabled) {
                            Modifier.border(
                                width = 0.6.dp,
                                brush = Brush.verticalGradient(
                                    listOf(
                                        Color.White.copy(alpha = if (isFilled) 0.35f else 0.65f),
                                        Color.White.copy(alpha = 0.05f),
                                    )
                                ),
                                shape = CircleShape,
                            )
                        } else Modifier
                    )
                    .clickable(
                        enabled = enabled,
                        interactionSource = interactionSource,
                        indication = null,
                        onClick = onClick,
                    )
                    .padding(horizontal = 4.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = title,
                    color = effectiveFg,
                    fontSize = 14.sp,
                    fontWeight = if (isFilled || isTinted) FontWeight.SemiBold else FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

// MARK: - TextField

@Composable
internal fun RenderDualStyleTextField(
    uiStyle: AndroidUIStyle,
    /// The scheme the SwiftUI tree resolved for this field. Hosts used to read
    /// the system setting here, which painted light chrome on a page that had
    /// forced dark.
    dark: Boolean,
    text: String,
    placeholder: String?,
    secure: Boolean,
    multiline: Boolean = false,
    plain: Boolean = false,
    enabled: Boolean,
    textColor: Color,
    textStyle: TextStyle,
    modifier: Modifier,
    onValueChange: (String) -> Unit,
    onSubmit: (() -> Unit)? = null,
) {
    val visualTransformation = if (secure && !multiline) PasswordVisualTransformation() else VisualTransformation.None
    val keyboardOptions = if (multiline) KeyboardOptions.Default else KeyboardOptions(imeAction = ImeAction.Done)
    val keyboardController = LocalSoftwareKeyboardController.current
    val keyboardActions = if (!multiline) {
        KeyboardActions(onDone = {
            keyboardController?.hide()
            onSubmit?.invoke()
        })
    } else {
        KeyboardActions.Default
    }
    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            if (plain) {
                // A `.plain` field draws no Material outline; its container
                // supplies the background, as on Apple and Harmony.
                RenderPlainTextField(
                    dark = dark,
                    text = text,
                    placeholder = placeholder,
                    multiline = multiline,
                    enabled = enabled,
                    textColor = textColor,
                    textStyle = textStyle,
                    cursorColor = MaterialTheme.colorScheme.primary,
                    modifier = modifier,
                    visualTransformation = visualTransformation,
                    keyboardOptions = keyboardOptions,
                    keyboardActions = keyboardActions,
                    onValueChange = onValueChange,
                )
            } else {
                // Material's OutlinedTextField insists on a 56dp box and pads
                // for a floating label we never use. Forcing 40dp on it clips
                // the glyphs, so draw the same outline ourselves around a
                // BasicTextField: one shared height, no clipped placeholders.
                RenderMaterialOutlinedTextField(
                    dark = dark,
                    text = text,
                    placeholder = placeholder,
                    multiline = multiline,
                    enabled = enabled,
                    textColor = textColor,
                    textStyle = textStyle,
                    modifier = modifier,
                    visualTransformation = visualTransformation,
                    keyboardOptions = keyboardOptions,
                    keyboardActions = keyboardActions,
                    onValueChange = onValueChange,
                )
            }
        }

        AndroidUIStyle.IOS -> {
            if (plain) {
                RenderPlainTextField(
                    dark = dark,
                    text = text,
                    placeholder = placeholder,
                    multiline = multiline,
                    enabled = enabled,
                    textColor = textColor,
                    textStyle = textStyle,
                    modifier = modifier,
                    visualTransformation = visualTransformation,
                    keyboardOptions = keyboardOptions,
                    keyboardActions = keyboardActions,
                    onValueChange = onValueChange,
                )
                return
            }
            val fillBg = if (dark) Color(0xFF2C2C2E) else Color(0x14767680)
            val resolvedTextColor = if (textColor != Color.Unspecified) textColor else if (dark) Color.White else Color.Black
            val placeholderColor = if (dark) Color(0x88EBEBF5) else Color(0x783C3C43)
            val shape = RoundedCornerShape(14.dp)

            Box(
                modifier = modifier
                    .fillMaxSize()
                    .clip(shape)
                    .background(fillBg)
                    .border(0.6.dp, Ios27Palette.specularRimBrush(dark), shape)
                    .padding(horizontal = 14.dp, vertical = if (multiline) 10.dp else 0.dp),
                contentAlignment = if (multiline) Alignment.TopStart else Alignment.CenterStart,
            ) {
                if (text.isEmpty() && !placeholder.isNullOrEmpty()) {
                    Text(
                        text = placeholder,
                        color = placeholderColor,
                        style = textStyle,
                        maxLines = if (multiline) Int.MAX_VALUE else 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                CrossSwiftTextInput(
                    text = text,
                    onValueChange = onValueChange,
                    enabled = enabled,
                    singleLine = !multiline,
                    textStyle = textStyle.copy(color = resolvedTextColor),
                    cursorBrush = SolidColor(Ios27Palette.SystemBlue),
                    visualTransformation = visualTransformation,
                    keyboardOptions = keyboardOptions,
                    keyboardActions = keyboardActions,
                    modifier = if (multiline) Modifier.fillMaxSize() else Modifier.fillMaxWidth(),
                )
            }
        }
    }
}

// Keep Compose's selection and IME composing range locally between updates.
// The native SwiftUI binding can echo each keystroke on a later frame; feeding
// that String straight back into BasicTextField used to reset cursor/composition.
@Composable
private fun CrossSwiftTextInput(
    text: String,
    onValueChange: (String) -> Unit,
    enabled: Boolean,
    singleLine: Boolean,
    textStyle: TextStyle,
    cursorBrush: Brush,
    visualTransformation: VisualTransformation,
    keyboardOptions: KeyboardOptions,
    keyboardActions: KeyboardActions,
    modifier: Modifier,
) {
    var value by remember { mutableStateOf(TextFieldValue(text, TextRange(text.length))) }
    var lastDispatched by remember { mutableStateOf(text) }
    LaunchedEffect(text) {
        // Only apply genuine external mutations (e.g. Clear/Reset from Swift);
        // ignore stale echoes of earlier keystrokes while newer input is local.
        if (text != value.text && text != lastDispatched) {
            value = TextFieldValue(text, TextRange(text.length))
            lastDispatched = text
        }
    }
    BasicTextField(
        value = value,
        onValueChange = { next ->
            value = next
            if (next.text != lastDispatched) {
                lastDispatched = next.text
                onValueChange(next.text)
            }
        },
        enabled = enabled,
        singleLine = singleLine,
        textStyle = textStyle,
        cursorBrush = cursorBrush,
        visualTransformation = visualTransformation,
        keyboardOptions = keyboardOptions,
        keyboardActions = keyboardActions,
        modifier = modifier,
    )
}

// MARK: - Material-style outlined TextField at the shared 40pt height

@Composable
private fun RenderMaterialOutlinedTextField(
    dark: Boolean,
    text: String,
    placeholder: String?,
    multiline: Boolean,
    enabled: Boolean,
    textColor: Color,
    textStyle: TextStyle,
    modifier: Modifier,
    visualTransformation: VisualTransformation,
    keyboardOptions: KeyboardOptions,
    keyboardActions: KeyboardActions,
    onValueChange: (String) -> Unit,
) {
    val resolvedTextColor = if (textColor != Color.Unspecified) textColor else MaterialTheme.colorScheme.onSurface
    val secondary = MaterialTheme.colorScheme.onSurfaceVariant
    val borderColor = MaterialTheme.colorScheme.outline
    val shape = RoundedCornerShape(8.dp)
    Box(
        modifier = modifier
            .fillMaxSize()
            .border(1.dp, borderColor, shape)
            .padding(horizontal = 12.dp, vertical = if (multiline) 6.dp else 0.dp),
        contentAlignment = if (multiline) Alignment.TopStart else Alignment.CenterStart,
    ) {
        if (text.isEmpty() && !placeholder.isNullOrEmpty()) {
            Text(
                text = placeholder,
                color = secondary,
                style = textStyle,
                maxLines = if (multiline) Int.MAX_VALUE else 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        CrossSwiftTextInput(
            text = text,
            onValueChange = onValueChange,
            enabled = enabled,
            singleLine = !multiline,
            textStyle = textStyle.copy(color = resolvedTextColor),
            cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
            visualTransformation = visualTransformation,
            keyboardOptions = keyboardOptions,
            keyboardActions = keyboardActions,
            modifier = if (multiline) Modifier.fillMaxSize() else Modifier.fillMaxWidth(),
        )
    }
}

// MARK: - Plain TextField

@Composable
private fun RenderPlainTextField(
    dark: Boolean,
    text: String,
    placeholder: String?,
    multiline: Boolean,
    enabled: Boolean,
    textColor: Color,
    textStyle: TextStyle,
    cursorColor: Color = Ios27Palette.SystemBlue,
    modifier: Modifier,
    visualTransformation: VisualTransformation,
    keyboardOptions: KeyboardOptions,
    keyboardActions: KeyboardActions,
    onValueChange: (String) -> Unit,
) {
    val resolvedTextColor = if (textColor != Color.Unspecified) textColor else if (dark) Color.White else Color.Black
    // Apple draws a placeholder as the field's own label colour at reduced
    // opacity. Doing the same keeps it legible whatever the scheme is, and
    // stops the placeholder from being the one part of the field that guesses
    // from the system setting.
    // A placeholder is the field's label colour, not a faded copy of it: at
    // 50% of an inherited grey it measured ~1.1:1 on the dark panel. Use the
    // label colours iOS uses (secondaryLabel), which read at 4.5:1 on both
    // schemes whatever colour the field inherited.
    val placeholderColor = if (dark) {
        Color(0xFF9A9AA0)
    } else {
        Color(0xFF6C6C72)
    }
    Box(
        modifier = modifier.fillMaxSize(),
        contentAlignment = if (multiline) Alignment.TopStart else Alignment.CenterStart,
    ) {
        if (text.isEmpty() && !placeholder.isNullOrEmpty()) {
            Text(
                text = placeholder,
                color = placeholderColor,
                style = textStyle,
                maxLines = if (multiline) Int.MAX_VALUE else 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        CrossSwiftTextInput(
            text = text,
            onValueChange = onValueChange,
            enabled = enabled,
            singleLine = !multiline,
            textStyle = textStyle.copy(color = resolvedTextColor),
            cursorBrush = SolidColor(cursorColor),
            visualTransformation = visualTransformation,
            keyboardOptions = keyboardOptions,
            keyboardActions = keyboardActions,
            modifier = Modifier.fillMaxSize(),
        )
    }
}

// MARK: - ProgressView & ActivityIndicator

@Composable
internal fun RenderDualStyleLinearProgress(
    uiStyle: AndroidUIStyle,
    progress: Double,
    tint: Color?,
    modifier: Modifier,
) {
    val clamped = progress.toFloat().coerceIn(0f, 1f)
    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            val active = tint ?: MaterialTheme.colorScheme.primary
            Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                LinearProgressIndicator(
                    progress = { clamped },
                    color = active,
                    trackColor = active.copy(alpha = 0.22f),
                    modifier = Modifier.fillMaxWidth().height(5.dp).clip(CircleShape),
                )
            }
        }

        AndroidUIStyle.IOS -> {
            val dark = LocalCrossSwiftDark.current
            val active = tint ?: Ios27Palette.SystemBlue
            val track = if (dark) Color(0x33FFFFFF) else Color(0x1F767680)
            Canvas(modifier = modifier.fillMaxSize()) {
                val h = 5.dp.toPx()
                val top = (size.height - h) / 2f
                val cr = CornerRadius(h / 2f, h / 2f)
                drawRoundRect(color = track, topLeft = Offset(0f, top), size = Size(size.width, h), cornerRadius = cr)
                if (clamped > 0f) {
                    drawRoundRect(
                        color = active,
                        topLeft = Offset(0f, top),
                        size = Size(size.width * clamped, h),
                        cornerRadius = cr,
                    )
                }
            }
        }
    }
}

@Composable
internal fun RenderDualStyleCircularProgress(
    uiStyle: AndroidUIStyle,
    tint: Color?,
    modifier: Modifier,
) {
    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            val color = tint ?: MaterialTheme.colorScheme.primary
            Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(
                    color = color,
                    strokeWidth = 2.5.dp,
                    modifier = Modifier.size(22.dp),
                )
            }
        }

        AndroidUIStyle.IOS -> {
            val dark = LocalCrossSwiftDark.current
            val baseColor = tint ?: if (dark) Color(0xFFEBEBF5) else Color(0xFF3C3C43)
            val transition = rememberInfiniteTransition(label = "iosSpinner")
            val phase by transition.animateFloat(
                initialValue = 0f,
                targetValue = 12f,
                animationSpec = infiniteRepeatable(
                    animation = tween(durationMillis = 900, easing = LinearEasing),
                    repeatMode = RepeatMode.Restart,
                ),
                label = "iosSpinnerPhase",
            )
            val activeSpoke = phase.toInt() % 12
            Canvas(modifier = modifier.fillMaxSize()) {
                val radius = minOf(size.width, size.height) / 2f
                val inner = radius * 0.48f
                val outer = radius * 0.92f
                val strokeW = (radius * 0.17f).coerceAtLeast(1.8.dp.toPx())
                val cx = size.width / 2f
                val cy = size.height / 2f
                for (i in 0 until 12) {
                    val dist = (i - activeSpoke + 12) % 12
                    val alpha = 0.22f + 0.78f * (dist / 11f)
                    val angle = (i * 30.0 - 90.0) * PI / 180.0
                    val cosA = cos(angle).toFloat()
                    val sinA = sin(angle).toFloat()
                    drawLine(
                        color = baseColor.copy(alpha = alpha),
                        start = Offset(cx + cosA * inner, cy + sinA * inner),
                        end = Offset(cx + cosA * outer, cy + sinA * outer),
                        strokeWidth = strokeW,
                        cap = StrokeCap.Round,
                    )
                }
            }
        }
    }
}

// MARK: - Navigation Bar (iOS 27 Floating Circular Liquid Glass Back Button vs Material 3 TopAppBar)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun RenderDualStyleNavigationBar(
    uiStyle: AndroidUIStyle,
    title: String,
    backTitle: String,
    canGoBack: Boolean,
    topSystemBarInset: Dp = 0.dp,
    startSystemBarInset: Dp = 0.dp,
    endSystemBarInset: Dp = 0.dp,
    modifier: Modifier,
    onBack: () -> Unit,
    onToggleStyle: (() -> Unit)? = null,
    actionsContent: (@Composable () -> Unit)? = null,
) {
    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            Surface(
                modifier = modifier.fillMaxSize(),
                color = MaterialTheme.colorScheme.background,
                contentColor = MaterialTheme.colorScheme.onSurface,
            ) {
                TopAppBar(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(
                            top = topSystemBarInset,
                            start = startSystemBarInset,
                            end = endSystemBarInset,
                        ),
                    windowInsets = WindowInsets(0, 0, 0, 0),
                    colors = TopAppBarDefaults.topAppBarColors(
                        containerColor = Color.Transparent,
                        titleContentColor = MaterialTheme.colorScheme.onSurface,
                        navigationIconContentColor = MaterialTheme.colorScheme.onSurface,
                        actionIconContentColor = MaterialTheme.colorScheme.onSurface,
                    ),
                    title = {
                        Text(
                            text = title,
                            style = MaterialTheme.typography.titleLarge,
                            fontWeight = FontWeight.Medium,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    },
                    navigationIcon = {
                        if (canGoBack) {
                            IconButton(onClick = onBack) {
                                DrawArrowBackIcon(color = MaterialTheme.colorScheme.onSurface)
                            }
                        }
                    },
                    actions = {
                        actionsContent?.invoke()
                        if (onToggleStyle != null) {
                            FilledTonalButton(
                                onClick = onToggleStyle,
                                contentPadding = PaddingValues(horizontal = 12.dp, vertical = 0.dp),
                                modifier = Modifier.padding(end = 8.dp).height(32.dp),
                            ) {
                                Text(
                                    text = "M3",
                                    fontSize = 12.sp,
                                    fontWeight = FontWeight.SemiBold,
                                )
                            }
                        }
                    },
                )
            }
        }

        AndroidUIStyle.IOS -> {
            val dark = LocalCrossSwiftDark.current
            val fg = if (dark) Color.White else Color.Black
            val interactionSource = remember { MutableInteractionSource() }
            val pressed by interactionSource.collectIsPressedAsState()
            val backScale by animateFloatAsState(
                targetValue = if (pressed) 0.92f else 1f,
                animationSpec = spring(dampingRatio = 0.7f, stiffness = 500f),
                label = "ios27BackScale",
            )

            Box(
                modifier = modifier
                    .fillMaxSize()
                    .background(Color.Transparent)
                    .padding(
                        top = topSystemBarInset,
                        start = startSystemBarInset + 16.dp,
                        end = endSystemBarInset + 16.dp,
                    ),
            ) {
                if (canGoBack) {
                    // iOS 27 floating circular Liquid Glass back button
                    Box(
                        modifier = Modifier
                            .align(Alignment.CenterStart)
                            .size(40.dp)
                            .graphicsLayer {
                                scaleX = backScale
                                scaleY = backScale
                            }
                            .ios27LiquidGlass(shape = CircleShape, dark = dark, elevation = 6.dp)
                            .clickable(
                                interactionSource = interactionSource,
                                indication = null,
                                onClick = onBack,
                            ),
                        contentAlignment = Alignment.Center,
                    ) {
                        DrawChevronBackIcon(color = fg)
                    }
                }

                Text(
                    text = title,
                    color = fg,
                    fontSize = 17.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier
                        .align(Alignment.Center)
                        .padding(horizontal = if (canGoBack || onToggleStyle != null || actionsContent != null) 88.dp else 16.dp),
                )

                Row(
                    modifier = Modifier.align(Alignment.CenterEnd),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    actionsContent?.invoke()
                    if (onToggleStyle != null) {
                        val pillInteraction = remember { MutableInteractionSource() }
                        val pillPressed by pillInteraction.collectIsPressedAsState()
                        val pillScale by animateFloatAsState(
                            targetValue = if (pillPressed) 0.94f else 1f,
                            animationSpec = spring(dampingRatio = 0.7f, stiffness = 500f),
                            label = "ios27StylePillScale",
                        )
                        Box(
                            modifier = Modifier
                                .height(34.dp)
                                .graphicsLayer {
                                    scaleX = pillScale
                                    scaleY = pillScale
                                }
                                .ios27LiquidGlass(shape = CircleShape, dark = dark, elevation = 6.dp)
                                .clickable(
                                    interactionSource = pillInteraction,
                                    indication = null,
                                    onClick = onToggleStyle,
                                )
                                .padding(horizontal = 12.dp),
                            contentAlignment = Alignment.Center,
                        ) {
                            Text(
                                text = "iOS 27",
                                color = Ios27Palette.SystemBlue,
                                fontSize = 12.sp,
                                fontWeight = FontWeight.SemiBold,
                            )
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Tab Bar (iOS 27 Floating Liquid Glass Pill vs Material 3 NavigationBar)

@Composable
internal fun RenderDualStyleTabBar(
    uiStyle: AndroidUIStyle,
    items: List<String>,
    itemIcons: List<String>,
    itemIconVectors: List<VectorIconData?> = emptyList(),
    selectedIndex: Int,
    tint: Color? = null,
    bottomSystemBarInset: Dp = 0.dp,
    startSystemBarInset: Dp = 0.dp,
    endSystemBarInset: Dp = 0.dp,
    modifier: Modifier,
    onSelect: (Int) -> Unit,
) {
    if (items.isEmpty()) return
    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            val dark = LocalCrossSwiftDark.current
            val barContainer = MaterialTheme.colorScheme.surfaceContainer
            val indicatorColor = if (tint != null) {
                lerp(barContainer, tint, if (dark) 0.24f else 0.14f)
            } else {
                MaterialTheme.colorScheme.secondaryContainer
            }
            val selectedIconColor = if (tint != null) {
                readableAccentInk(tint, dark)
            } else {
                MaterialTheme.colorScheme.onSecondaryContainer
            }
            val selectedTextColor = MaterialTheme.colorScheme.onSurface
            val unselectedColor = MaterialTheme.colorScheme.onSurfaceVariant

            val itemColors = NavigationBarItemDefaults.colors(
                selectedIconColor = selectedIconColor,
                selectedTextColor = selectedTextColor,
                indicatorColor = indicatorColor,
                unselectedIconColor = unselectedColor,
                unselectedTextColor = unselectedColor,
            )

            Surface(
                modifier = modifier.fillMaxSize(),
                color = barContainer,
                contentColor = MaterialTheme.colorScheme.onSurface,
            ) {
                NavigationBar(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(
                            start = startSystemBarInset,
                            end = endSystemBarInset,
                            bottom = bottomSystemBarInset,
                        ),
                    containerColor = Color.Transparent,
                    contentColor = MaterialTheme.colorScheme.onSurface,
                    tonalElevation = 0.dp,
                    windowInsets = WindowInsets(0, 0, 0, 0),
                ) {
                    items.forEachIndexed { idx, label ->
                        val selected = idx == selectedIndex
                        val iconName = itemIcons.getOrNull(idx) ?: ""
                        val iconVec = itemIconVectors.getOrNull(idx)
                        NavigationBarItem(
                            selected = selected,
                            onClick = { onSelect(idx) },
                            colors = itemColors,
                            icon = {
                                RenderVectorIconGlyph(
                                    icon = iconVec,
                                    fallbackName = iconName,
                                    color = if (selected) selectedIconColor else unselectedColor,
                                    size = 22.dp,
                                )
                            },
                            label = {
                                Text(
                                    text = label,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                                )
                            },
                        )
                    }
                }
            }
        }

        AndroidUIStyle.IOS -> {
            val dark = LocalCrossSwiftDark.current
            val accent = tint ?: Ios27Palette.SystemBlue
            val pillBg = if (dark) Color(0x30FFFFFF) else accent.copy(alpha = 0.12f)
            val inactiveFg = if (dark) Color(0xFF98989D) else Color(0xFF6E6E73)

            Box(
                modifier = modifier
                    .fillMaxSize()
                    .padding(
                        start = startSystemBarInset + 18.dp,
                        end = endSystemBarInset + 18.dp,
                        top = 6.dp,
                        bottom = bottomSystemBarInset + 6.dp,
                    ),
                contentAlignment = Alignment.Center,
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxSize()
                        .ios27LiquidGlass(shape = CircleShape, dark = dark, elevation = 12.dp)
                        .padding(horizontal = 5.dp, vertical = 5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    items.forEachIndexed { idx, label ->
                        val selected = idx == selectedIndex
                        val color = if (selected) accent else inactiveFg
                        val iconName = itemIcons.getOrNull(idx) ?: ""
                        val iconVec = itemIconVectors.getOrNull(idx)
                        Column(
                            modifier = Modifier
                                .weight(1f)
                                .fillMaxHeight()
                                .clip(CircleShape)
                                .background(if (selected) pillBg else Color.Transparent)
                                .then(
                                    if (selected) {
                                        Modifier.border(0.6.dp, Ios27Palette.specularRimBrush(dark), CircleShape)
                                    } else Modifier
                                )
                                .clickable { onSelect(idx) },
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.Center,
                        ) {
                            RenderVectorIconGlyph(
                                icon = iconVec,
                                fallbackName = iconName,
                                color = color,
                                size = 20.dp,
                            )
                            Spacer(Modifier.height(2.dp))
                            Text(
                                text = label,
                                color = color,
                                fontSize = 11.sp,
                                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Alert Dialog (iOS 27 Liquid Glass Modal vs Material 3 AlertDialog)

@Composable
internal fun RenderDualStyleAlert(
    uiStyle: AndroidUIStyle,
    title: String,
    message: String,
    actions: List<AlertActionItem>,
    onAction: (Int) -> Unit,
    onDismiss: () -> Unit,
) {
    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            val cancelIdx = actions.indexOfFirst { it.role == "cancel" }
            val confirmIdx = actions.indexOfFirst { it.role != "cancel" }.takeIf { it >= 0 } ?: 0
            AlertDialog(
                onDismissRequest = onDismiss,
                containerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
                titleContentColor = MaterialTheme.colorScheme.onSurface,
                textContentColor = MaterialTheme.colorScheme.onSurfaceVariant,
                title = if (title.isNotEmpty()) { { Text(title) } } else null,
                text = if (message.isNotEmpty()) { { Text(message) } } else null,
                confirmButton = {
                    if (actions.size <= 2) {
                        val act = actions[confirmIdx]
                        TextButton(
                            onClick = { onAction(confirmIdx) },
                            enabled = act.enabled,
                        ) {
                            Text(
                                act.title,
                                color = if (act.role == "destructive") MaterialTheme.colorScheme.error else Color.Unspecified,
                            )
                        }
                    } else {
                        Column(horizontalAlignment = Alignment.End) {
                            actions.forEachIndexed { idx, act ->
                                TextButton(
                                    onClick = { onAction(idx) },
                                    enabled = act.enabled,
                                ) {
                                    Text(
                                        act.title,
                                        color = if (act.role == "destructive") MaterialTheme.colorScheme.error else Color.Unspecified,
                                    )
                                }
                            }
                        }
                    }
                },
                dismissButton = if (actions.size == 2 && cancelIdx >= 0 && cancelIdx != confirmIdx) {
                    {
                        val act = actions[cancelIdx]
                        TextButton(onClick = { onAction(cancelIdx) }, enabled = act.enabled) {
                            Text(act.title)
                        }
                    }
                } else null,
            )
        }

        AndroidUIStyle.IOS -> {
            val dark = LocalCrossSwiftDark.current
            val surface = if (dark) Ios27Palette.AlertSurfaceDark else Ios27Palette.AlertSurfaceLight
            val btnFill = if (dark) Ios27Palette.AlertButtonDark else Ios27Palette.AlertButtonLight
            val titleColor = if (dark) Color.White else Color.Black
            val msgColor = if (dark) Color(0xCCEBEBF5) else Color(0xB83C3C43)
            val sideBySide = actions.size == 2 && actions.all { it.title.length <= 14 }
            val shape = RoundedCornerShape(28.dp)

            Dialog(
                onDismissRequest = onDismiss,
                properties = DialogProperties(usePlatformDefaultWidth = false),
            ) {
                Box(
                    modifier = Modifier
                        .widthIn(min = 276.dp, max = 316.dp)
                        .ios27LiquidGlass(shape = shape, dark = dark, elevation = 24.dp, fillOverride = surface)
                        .padding(horizontal = 20.dp, vertical = 22.dp),
                ) {
                    Column(
                        horizontalAlignment = Alignment.Start,
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        if (title.isNotEmpty()) {
                            Text(
                                text = title,
                                color = titleColor,
                                fontSize = 17.sp,
                                fontWeight = FontWeight.SemiBold,
                            )
                        }
                        if (message.isNotEmpty()) {
                            Text(
                                text = message,
                                color = msgColor,
                                fontSize = 14.sp,
                                lineHeight = 19.sp,
                            )
                        }
                        Spacer(Modifier.height(6.dp))
                        if (sideBySide) {
                            Row(
                                modifier = Modifier.fillMaxWidth(),
                                horizontalArrangement = Arrangement.spacedBy(10.dp),
                            ) {
                                actions.forEachIndexed { idx, act ->
                                    IosAlertPillButton(
                                        action = act,
                                        fill = btnFill,
                                        dark = dark,
                                        modifier = Modifier.weight(1f),
                                        onClick = { onAction(idx) },
                                    )
                                }
                            }
                        } else {
                            Column(
                                modifier = Modifier.fillMaxWidth(),
                                verticalArrangement = Arrangement.spacedBy(8.dp),
                            ) {
                                actions.forEachIndexed { idx, act ->
                                    IosAlertPillButton(
                                        action = act,
                                        fill = btnFill,
                                        dark = dark,
                                        modifier = Modifier.fillMaxWidth(),
                                        onClick = { onAction(idx) },
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun IosAlertPillButton(
    action: AlertActionItem,
    fill: Color,
    dark: Boolean,
    modifier: Modifier,
    onClick: () -> Unit,
) {
    val interactionSource = remember { MutableInteractionSource() }
    val pressed by interactionSource.collectIsPressedAsState()
    val scale by animateFloatAsState(
        targetValue = if (pressed && action.enabled) 0.96f else 1f,
        animationSpec = spring(dampingRatio = 0.72f, stiffness = 500f),
        label = "ios27AlertBtnScale",
    )
    val textColor = when {
        !action.enabled -> (if (dark) Color.White else Color.Black).copy(alpha = 0.35f)
        action.role == "destructive" -> Ios27Palette.SystemRed
        action.role == "cancel" -> if (dark) Color.White else Color.Black
        else -> if (dark) Color.White else Color.Black
    }
    Box(
        modifier = modifier
            .height(44.dp)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .clip(CircleShape)
            .background(fill)
            .border(0.6.dp, Ios27Palette.specularRimBrush(dark), CircleShape)
            .clickable(
                enabled = action.enabled,
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick,
            )
            .padding(horizontal = 12.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = action.title,
            color = textColor,
            fontSize = 16.sp,
            fontWeight = if (action.role == "cancel") FontWeight.Medium else FontWeight.SemiBold,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

// MARK: - Crisp Built-In Glyphs

@Composable
private fun DrawChevronBackIcon(color: Color) {
    Canvas(modifier = Modifier.size(11.dp, 18.dp)) {
        val stroke = 2.2.dp.toPx()
        drawLine(color, Offset(size.width * 0.76f, size.height * 0.14f), Offset(size.width * 0.22f, size.height * 0.5f), stroke, StrokeCap.Round)
        drawLine(color, Offset(size.width * 0.22f, size.height * 0.5f), Offset(size.width * 0.76f, size.height * 0.86f), stroke, StrokeCap.Round)
    }
}

@Composable
private fun DrawArrowBackIcon(color: Color) {
    Canvas(modifier = Modifier.size(20.dp)) {
        val stroke = 2.dp.toPx()
        drawLine(color, Offset(size.width * 0.82f, size.height * 0.5f), Offset(size.width * 0.22f, size.height * 0.5f), stroke, StrokeCap.Round)
        drawLine(color, Offset(size.width * 0.48f, size.height * 0.22f), Offset(size.width * 0.2f, size.height * 0.5f), stroke, StrokeCap.Round)
        drawLine(color, Offset(size.width * 0.2f, size.height * 0.5f), Offset(size.width * 0.48f, size.height * 0.78f), stroke, StrokeCap.Round)
    }
}

@Composable
private fun RenderVectorIconGlyph(
    icon: VectorIconData?,
    fallbackName: String,
    color: Color,
    size: Dp = 22.dp,
) {
    if (icon != null && icon.bounds.size == 4 && icon.layers.isNotEmpty()) {
        Canvas(modifier = Modifier.size(size)) {
            val vbX = icon.bounds[0].toFloat()
            val vbY = icon.bounds[1].toFloat()
            val vbW = icon.bounds[2].toFloat().coerceAtLeast(0.001f)
            val vbH = icon.bounds[3].toFloat().coerceAtLeast(0.001f)
            val scale = minOf(this.size.width / vbW, this.size.height / vbH)
            val tx = (this.size.width - vbW * scale) / 2f - vbX * scale
            val ty = (this.size.height - vbH * scale) / 2f - vbY * scale
            val combinedFill = Path().apply { fillType = PathFillType.EvenOdd }
            var hasFill = false
            for (layer in icon.layers) {
                if (layer.fill != null) {
                    appendComposePath(combinedFill, layer.commands, scale, tx, ty)
                    hasFill = true
                }
            }
            if (hasFill) {
                drawPath(path = combinedFill, color = color, style = Fill)
            }
            for (layer in icon.layers) {
                if (layer.stroke != null) {
                    val path = buildComposePath(layer.commands, scale, tx, ty)
                    val sw = (layer.strokeWidth.toFloat().coerceAtLeast(0.5f) * scale)
                    val effect = layer.dash?.takeIf { it.isNotEmpty() }?.let { pattern ->
                        PathEffect.dashPathEffect(
                            pattern.map { (it * scale).toFloat() }.toFloatArray(),
                            0f,
                        )
                    }
                    drawPath(
                        path = path,
                        color = color,
                        style = Stroke(
                            width = sw,
                            cap = StrokeCap.Round,
                            join = StrokeJoin.Round,
                            pathEffect = effect,
                        ),
                    )
                }
            }
        }
    } else {
        DrawTabGlyph(name = fallbackName, color = color)
    }
}

@Composable
private fun DrawTabGlyph(name: String, color: Color) {
    Canvas(modifier = Modifier.size(20.dp)) {
        val sw = 1.8.dp.toPx()
        val w = size.width
        val h = size.height
        when {
            name.contains("house") -> {
                drawLine(color, Offset(w * 0.15f, h * 0.48f), Offset(w * 0.5f, h * 0.15f), sw, StrokeCap.Round)
                drawLine(color, Offset(w * 0.5f, h * 0.15f), Offset(w * 0.85f, h * 0.48f), sw, StrokeCap.Round)
                drawLine(color, Offset(w * 0.24f, h * 0.44f), Offset(w * 0.24f, h * 0.85f), sw, StrokeCap.Round)
                drawLine(color, Offset(w * 0.76f, h * 0.44f), Offset(w * 0.76f, h * 0.85f), sw, StrokeCap.Round)
                drawLine(color, Offset(w * 0.24f, h * 0.85f), Offset(w * 0.76f, h * 0.85f), sw, StrokeCap.Round)
            }
            name.contains("magnifyingglass") -> {
                drawCircle(color, radius = w * 0.28f, center = Offset(w * 0.43f, h * 0.43f), style = Stroke(sw))
                drawLine(color, Offset(w * 0.64f, h * 0.64f), Offset(w * 0.86f, h * 0.86f), sw, StrokeCap.Round)
            }
            name.contains("person") -> {
                drawCircle(color, radius = w * 0.18f, center = Offset(w * 0.5f, h * 0.3f), style = Stroke(sw))
                drawArc(
                    color = color,
                    startAngle = 200f,
                    sweepAngle = 140f,
                    useCenter = false,
                    topLeft = Offset(w * 0.16f, h * 0.54f),
                    size = Size(w * 0.68f, h * 0.55f),
                    style = Stroke(sw, cap = StrokeCap.Round),
                )
            }
            else -> {
                drawCircle(color, radius = w * 0.3f, center = Offset(w * 0.5f, h * 0.5f), style = Stroke(sw))
            }
        }
    }
}

// MARK: - Divider (Material 3 HorizontalDivider vs iOS 27 Hairline)

@Composable
internal fun RenderDualStyleDivider(
    uiStyle: AndroidUIStyle,
    modifier: Modifier,
) {
    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                HorizontalDivider(
                    thickness = 1.dp,
                    color = MaterialTheme.colorScheme.outlineVariant,
                )
            }
        }

        AndroidUIStyle.IOS -> {
            val dark = LocalCrossSwiftDark.current
            val color = if (dark) Color(0x28FFFFFF) else Color(0x1E3C3C43)
            Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                HorizontalDivider(thickness = 0.5.dp, color = color)
            }
        }
    }
}

// MARK: - Grouped Section Card (Material 3 OutlinedCard)

@Composable
internal fun RenderMaterial3SectionCard(modifier: Modifier) {
    OutlinedCard(
        modifier = modifier.fillMaxSize(),
        shape = MaterialTheme.shapes.large,
        colors = CardDefaults.outlinedCardColors(
            containerColor = MaterialTheme.colorScheme.surfaceContainerLow,
        ),
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
    ) {}
}

// MARK: - Checkbox (Material 3 Checkbox vs iOS 27 Circular Checkmark)

@Composable
internal fun RenderDualStyleCheckbox(
    uiStyle: AndroidUIStyle,
    checked: Boolean,
    enabled: Boolean,
    tint: Color?,
    modifier: Modifier,
    onCheckedChange: (Boolean) -> Unit,
) {
    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            val activeTint = tint ?: MaterialTheme.colorScheme.primary
            Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Checkbox(
                    checked = checked,
                    onCheckedChange = onCheckedChange,
                    enabled = enabled,
                    colors = CheckboxDefaults.colors(
                        checkedColor = activeTint,
                        checkmarkColor = contrastOn(activeTint),
                        uncheckedColor = MaterialTheme.colorScheme.onSurfaceVariant,
                    ),
                )
            }
        }

        AndroidUIStyle.IOS -> {
            val dark = LocalCrossSwiftDark.current
            val accent = tint ?: Ios27Palette.SystemBlue
            val borderCol = if (dark) Color(0x66EBEBF5) else Color(0x4D3C3C43)
            Box(
                modifier = modifier
                    .fillMaxSize()
                    .clickable(
                        enabled = enabled,
                        interactionSource = remember { MutableInteractionSource() },
                        indication = null,
                    ) { onCheckedChange(!checked) },
                contentAlignment = Alignment.Center,
            ) {
                Canvas(modifier = Modifier.size(22.dp)) {
                    if (checked) {
                        drawCircle(color = accent.copy(alpha = if (enabled) 1f else 0.4f))
                        val sw = 2.dp.toPx()
                        drawLine(
                            Color.White,
                            Offset(size.width * 0.27f, size.height * 0.52f),
                            Offset(size.width * 0.44f, size.height * 0.69f),
                            sw,
                            StrokeCap.Round,
                        )
                        drawLine(
                            Color.White,
                            Offset(size.width * 0.44f, size.height * 0.69f),
                            Offset(size.width * 0.74f, size.height * 0.34f),
                            sw,
                            StrokeCap.Round,
                        )
                    } else {
                        drawCircle(color = borderCol, style = Stroke(width = 1.6.dp.toPx()))
                    }
                }
            }
        }
    }
}

// MARK: - Menu / Picker(.menu) (Material 3 DropdownMenu vs iOS 27 Glass Menu)

@Composable
internal fun RenderDualStyleMenu(
    uiStyle: AndroidUIStyle,
    title: String,
    items: List<String>,
    selectedIndex: Int,
    enabled: Boolean,
    tint: Color?,
    modifier: Modifier,
    onSelect: (Int) -> Unit,
) {
    var expanded by remember { mutableStateOf(false) }
    val displayTitle = items.getOrNull(selectedIndex) ?: title

    Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.CenterStart) {
        when (uiStyle) {
            AndroidUIStyle.ANDROID_NATIVE -> {
                val dark = LocalCrossSwiftDark.current
                val accentInk = if (tint != null) {
                    readableAccentInk(tint, dark)
                } else {
                    readableAccentInk(MaterialTheme.colorScheme.primary, dark)
                }
                OutlinedButton(
                    onClick = { if (enabled) expanded = true },
                    enabled = enabled,
                    colors = ButtonDefaults.outlinedButtonColors(contentColor = accentInk),
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outline),
                    contentPadding = PaddingValues(horizontal = 12.dp, vertical = 0.dp),
                    modifier = Modifier.fillMaxSize(),
                ) {
                    Text(displayTitle, fontSize = 14.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }

            AndroidUIStyle.IOS -> {
                val dark = LocalCrossSwiftDark.current
                val accent = tint ?: Ios27Palette.SystemBlue
                val bg = if (dark) Ios27Palette.FillTertiaryDark else Ios27Palette.FillTertiaryLight
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .clip(CircleShape)
                        .background(bg)
                        .border(0.6.dp, Ios27Palette.specularRimBrush(dark), CircleShape)
                        .clickable(enabled = enabled) { expanded = true }
                        .padding(horizontal = 12.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = "$displayTitle ⌄",
                        color = accent.copy(alpha = if (enabled) 1f else 0.4f),
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Medium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }

        DropdownMenu(
            expanded = expanded,
            onDismissRequest = { expanded = false },
            containerColor = MaterialTheme.colorScheme.surfaceContainer,
        ) {
            items.forEachIndexed { idx, label ->
                DropdownMenuItem(
                    text = {
                        Text(
                            text = if (idx == selectedIndex) "✓  $label" else label,
                            fontWeight = if (idx == selectedIndex) FontWeight.SemiBold else FontWeight.Normal,
                        )
                    },
                    onClick = {
                        expanded = false
                        onSelect(idx)
                    },
                )
            }
        }
    }
}

// MARK: - Sheet (Material 3 ModalBottomSheet vs iOS 27 Sheet)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun RenderDualStyleSheet(
    uiStyle: AndroidUIStyle,
    onDismiss: () -> Unit,
    content: @Composable () -> Unit,
) {
    val dark = LocalCrossSwiftDark.current
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val shape = when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> MaterialTheme.shapes.extraLarge
        AndroidUIStyle.IOS -> RoundedCornerShape(topStart = 36.dp, topEnd = 36.dp)
    }
    val containerColor = when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> MaterialTheme.colorScheme.surfaceContainerLow
        AndroidUIStyle.IOS -> if (dark) Color(0xFF1C1C1E) else Color(0xFFF2F2F7)
    }

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        shape = shape,
        containerColor = containerColor,
        contentColor = MaterialTheme.colorScheme.onSurface,
    ) {
        Box(
            modifier = Modifier.fillMaxWidth(),
            contentAlignment = Alignment.TopCenter,
        ) {
            content()
        }
    }
}

// MARK: - Search Bar (Material 3 Pill SearchBar vs iOS 27 Search Field)

@Composable
internal fun RenderDualStyleSearchBar(
    uiStyle: AndroidUIStyle,
    dark: Boolean,
    text: String,
    placeholder: String?,
    enabled: Boolean,
    modifier: Modifier,
    onValueChange: (String) -> Unit,
    onSubmit: (() -> Unit)? = null,
) {
    val keyboardController = LocalSoftwareKeyboardController.current
    val keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search)
    val keyboardActions = KeyboardActions(
        onSearch = {
            keyboardController?.hide()
            onSubmit?.invoke()
        },
        onDone = {
            keyboardController?.hide()
            onSubmit?.invoke()
        },
    )
    var isFocused by remember { mutableStateOf(false) }

    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            val containerColor = MaterialTheme.colorScheme.surfaceContainerHigh
            val borderStroke = if (isFocused) {
                BorderStroke(1.5.dp, MaterialTheme.colorScheme.primary)
            } else {
                BorderStroke(0.5.dp, MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.55f))
            }
            val iconColor = if (isFocused) {
                MaterialTheme.colorScheme.primary
            } else {
                MaterialTheme.colorScheme.onSurfaceVariant
            }
            val textStyle = MaterialTheme.typography.bodyMedium.copy(
                color = MaterialTheme.colorScheme.onSurface,
            )

            Surface(
                modifier = modifier.fillMaxSize(),
                shape = CircleShape,
                color = containerColor,
                contentColor = MaterialTheme.colorScheme.onSurface,
                border = borderStroke,
                tonalElevation = 0.dp,
            ) {
                Row(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(start = 14.dp, end = if (text.isNotEmpty()) 6.dp else 14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    DrawSearchIcon(color = iconColor)
                    Box(
                        modifier = Modifier.weight(1f),
                        contentAlignment = Alignment.CenterStart,
                    ) {
                        if (text.isEmpty()) {
                            Text(
                                text = placeholder?.takeIf { it.isNotEmpty() } ?: "Search",
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                style = MaterialTheme.typography.bodyMedium,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        CrossSwiftTextInput(
                            text = text,
                            onValueChange = onValueChange,
                            enabled = enabled,
                            singleLine = true,
                            textStyle = textStyle,
                            cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
                            visualTransformation = VisualTransformation.None,
                            keyboardOptions = keyboardOptions,
                            keyboardActions = keyboardActions,
                            modifier = Modifier
                                .fillMaxWidth()
                                .onFocusChanged { isFocused = it.isFocused },
                        )
                    }
                    if (text.isNotEmpty() && enabled) {
                        IconButton(
                            onClick = { onValueChange("") },
                            modifier = Modifier
                                .size(28.dp)
                                .semantics { contentDescription = "Clear search" },
                        ) {
                            DrawClearIcon(color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }
        }

        AndroidUIStyle.IOS -> {
            val fillBg = if (dark) Ios27Palette.FillTertiaryDark else Ios27Palette.FillTertiaryLight
            val textColor = if (dark) Color.White else Color.Black
            val placeholderColor = if (dark) Color(0x88EBEBF5) else Color(0x783C3C43)
            Row(
                modifier = modifier
                    .fillMaxSize()
                    .clip(CircleShape)
                    .background(fillBg)
                    .border(0.6.dp, Ios27Palette.specularRimBrush(dark), CircleShape)
                    .padding(horizontal = 12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                DrawSearchIcon(color = placeholderColor)
                Box(
                    modifier = Modifier.weight(1f),
                    contentAlignment = Alignment.CenterStart,
                ) {
                    if (text.isEmpty()) {
                        Text(
                            text = placeholder?.takeIf { it.isNotEmpty() } ?: "Search",
                            color = placeholderColor,
                            fontSize = 15.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    CrossSwiftTextInput(
                        text = text,
                        onValueChange = onValueChange,
                        enabled = enabled,
                        singleLine = true,
                        textStyle = TextStyle(fontSize = 15.sp, color = textColor),
                        cursorBrush = SolidColor(Ios27Palette.SystemBlue),
                        visualTransformation = VisualTransformation.None,
                        keyboardOptions = keyboardOptions,
                        keyboardActions = keyboardActions,
                        modifier = Modifier
                            .fillMaxWidth()
                            .onFocusChanged { isFocused = it.isFocused },
                    )
                }
                if (text.isNotEmpty() && enabled) {
                    Box(
                        modifier = Modifier
                            .size(20.dp)
                            .clip(CircleShape)
                            .background(placeholderColor.copy(alpha = 0.25f))
                            .clickable { onValueChange("") },
                        contentAlignment = Alignment.Center,
                    ) {
                        DrawClearIcon(color = placeholderColor, size = 12.dp)
                    }
                }
            }
        }
    }
}

// MARK: - Confirmation Dialog (Material 3 ModalBottomSheet Action List vs iOS 27 Action Sheet)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun RenderDualStyleConfirmationDialog(
    uiStyle: AndroidUIStyle,
    title: String,
    message: String,
    actions: List<AlertActionItem>,
    onAction: (Int) -> Unit,
    onDismiss: () -> Unit,
) {
    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
            val nonCancelIndices = actions.indices.filter { actions[it].role != "cancel" }
            val cancelIndices = actions.indices.filter { actions[it].role == "cancel" }

            ModalBottomSheet(
                onDismissRequest = onDismiss,
                sheetState = sheetState,
                shape = MaterialTheme.shapes.extraLarge,
                containerColor = MaterialTheme.colorScheme.surfaceContainerLow,
                contentColor = MaterialTheme.colorScheme.onSurface,
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(bottom = 16.dp),
                ) {
                    if (title.isNotEmpty() || message.isNotEmpty()) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = 24.dp)
                                .padding(bottom = 12.dp),
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            if (title.isNotEmpty()) {
                                Text(
                                    text = title,
                                    style = MaterialTheme.typography.titleMedium,
                                    fontWeight = FontWeight.SemiBold,
                                    color = MaterialTheme.colorScheme.onSurface,
                                )
                            }
                            if (message.isNotEmpty()) {
                                Text(
                                    text = message,
                                    style = MaterialTheme.typography.bodyMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                        }
                        HorizontalDivider(color = MaterialTheme.colorScheme.outlineVariant)
                    }

                    nonCancelIndices.forEach { idx ->
                        val act = actions[idx]
                        val isDestructive = act.role == "destructive"
                        val inkColor = when {
                            !act.enabled -> MaterialTheme.colorScheme.onSurface.copy(alpha = 0.38f)
                            isDestructive -> MaterialTheme.colorScheme.error
                            else -> MaterialTheme.colorScheme.onSurface
                        }
                        ListItem(
                            headlineContent = {
                                Text(
                                    text = act.title,
                                    style = MaterialTheme.typography.bodyLarge,
                                    fontWeight = if (isDestructive) FontWeight.SemiBold else FontWeight.Medium,
                                    color = inkColor,
                                )
                            },
                            colors = ListItemDefaults.colors(
                                containerColor = Color.Transparent,
                                headlineColor = inkColor,
                            ),
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable(enabled = act.enabled) { onAction(idx) },
                        )
                    }

                    if (cancelIndices.isNotEmpty()) {
                        HorizontalDivider(
                            modifier = Modifier.padding(vertical = 4.dp),
                            color = MaterialTheme.colorScheme.outlineVariant,
                        )
                        cancelIndices.forEach { idx ->
                            val act = actions[idx]
                            ListItem(
                                headlineContent = {
                                    Text(
                                        text = act.title,
                                        style = MaterialTheme.typography.bodyLarge,
                                        fontWeight = FontWeight.Medium,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    )
                                },
                                colors = ListItemDefaults.colors(
                                    containerColor = Color.Transparent,
                                    headlineColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                ),
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable(enabled = act.enabled) { onAction(idx) },
                            )
                        }
                    }
                }
            }
        }

        AndroidUIStyle.IOS -> {
            val dark = LocalCrossSwiftDark.current
            val surface = if (dark) Ios27Palette.AlertSurfaceDark else Ios27Palette.AlertSurfaceLight
            val dividerColor = if (dark) Color(0x28FFFFFF) else Color(0x1E3C3C43)
            val titleColor = if (dark) Color(0x99EBEBF5) else Color(0x993C3C43)
            val nonCancelIndices = actions.indices.filter { actions[it].role != "cancel" }
            val cancelIndices = actions.indices.filter { actions[it].role == "cancel" }

            Dialog(
                onDismissRequest = onDismiss,
                properties = DialogProperties(usePlatformDefaultWidth = false),
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                            onClick = onDismiss,
                        )
                        .navigationBarsPadding()
                        .padding(horizontal = 12.dp, vertical = 16.dp),
                    contentAlignment = Alignment.BottomCenter,
                ) {
                    Column(
                        modifier = Modifier.fillMaxWidth(),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .ios27LiquidGlass(
                                    shape = RoundedCornerShape(22.dp),
                                    dark = dark,
                                    elevation = 18.dp,
                                    fillOverride = surface,
                                ),
                            horizontalAlignment = Alignment.CenterHorizontally,
                        ) {
                            if (title.isNotEmpty() || message.isNotEmpty()) {
                                Column(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .padding(horizontal = 16.dp, vertical = 14.dp),
                                    horizontalAlignment = Alignment.CenterHorizontally,
                                    verticalArrangement = Arrangement.spacedBy(4.dp),
                                ) {
                                    if (title.isNotEmpty()) {
                                        Text(
                                            text = title,
                                            color = titleColor,
                                            fontSize = 13.sp,
                                            fontWeight = FontWeight.SemiBold,
                                            textAlign = TextAlign.Center,
                                        )
                                    }
                                    if (message.isNotEmpty()) {
                                        Text(
                                            text = message,
                                            color = titleColor,
                                            fontSize = 12.sp,
                                            textAlign = TextAlign.Center,
                                        )
                                    }
                                }
                                HorizontalDivider(thickness = 0.5.dp, color = dividerColor)
                            }
                            nonCancelIndices.forEachIndexed { pos, idx ->
                                val act = actions[idx]
                                if (pos > 0) {
                                    HorizontalDivider(thickness = 0.5.dp, color = dividerColor)
                                }
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .height(52.dp)
                                        .clickable(enabled = act.enabled) { onAction(idx) },
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        text = act.title,
                                        color = when {
                                            !act.enabled -> titleColor.copy(alpha = 0.45f)
                                            act.role == "destructive" -> Ios27Palette.SystemRed
                                            else -> Ios27Palette.SystemBlue
                                        },
                                        fontSize = 17.sp,
                                        fontWeight = FontWeight.Normal,
                                    )
                                }
                            }
                        }

                        cancelIndices.forEach { idx ->
                            val act = actions[idx]
                            Box(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(52.dp)
                                    .ios27LiquidGlass(
                                        shape = RoundedCornerShape(22.dp),
                                        dark = dark,
                                        elevation = 16.dp,
                                        fillOverride = surface,
                                    )
                                    .clickable(enabled = act.enabled) { onAction(idx) },
                                contentAlignment = Alignment.Center,
                            ) {
                                Text(
                                    text = act.title,
                                    color = Ios27Palette.SystemBlue,
                                    fontSize = 17.sp,
                                    fontWeight = FontWeight.SemiBold,
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Popover (Material 3 DropdownMenu Elevated Card vs iOS 27 Glass Popover)

@Composable
internal fun RenderDualStylePopover(
    uiStyle: AndroidUIStyle,
    contentWidth: Dp,
    contentHeight: Dp,
    onDismiss: () -> Unit,
    content: @Composable () -> Unit,
) {
    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            Box(modifier = Modifier.size(0.dp)) {
                DropdownMenu(
                    expanded = true,
                    onDismissRequest = onDismiss,
                    offset = DpOffset(0.dp, 0.dp),
                    shape = RoundedCornerShape(16.dp),
                    containerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
                    tonalElevation = 3.dp,
                    shadowElevation = 6.dp,
                    border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
                ) {
                    Box(modifier = Modifier.size(width = contentWidth, height = contentHeight)) {
                        content()
                    }
                }
            }
        }

        AndroidUIStyle.IOS -> {
            val dark = LocalCrossSwiftDark.current
            Popup(
                onDismissRequest = onDismiss,
                properties = PopupProperties(focusable = true),
            ) {
                Box(
                    modifier = Modifier
                        .size(width = contentWidth, height = contentHeight)
                        .ios27LiquidGlass(
                            shape = RoundedCornerShape(16.dp),
                            dark = dark,
                            elevation = 16.dp,
                        ),
                ) {
                    content()
                }
            }
        }
    }
}

// MARK: - DisclosureGroup Expandable Header (Material 3 Expandable Row with Animated Chevron)

@Composable
internal fun RenderDualStyleDisclosureHeader(
    uiStyle: AndroidUIStyle,
    expanded: Boolean,
    enabled: Boolean,
    modifier: Modifier,
    onToggle: () -> Unit,
    labelContent: @Composable () -> Unit,
) {
    when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> {
            val rotation by animateFloatAsState(
                targetValue = if (expanded) 180f else 0f,
                animationSpec = spring(dampingRatio = 0.78f, stiffness = 420f),
                label = "m3DisclosureChevron",
            )
            val chevronColor = if (enabled) {
                MaterialTheme.colorScheme.onSurfaceVariant
            } else {
                MaterialTheme.colorScheme.onSurface.copy(alpha = 0.38f)
            }
            Row(
                modifier = modifier
                    .fillMaxSize()
                    .clip(RoundedCornerShape(8.dp))
                    .clickable(enabled = enabled, onClick = onToggle),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier.weight(1f).fillMaxHeight(),
                    contentAlignment = Alignment.CenterStart,
                ) {
                    labelContent()
                }
                Box(
                    modifier = Modifier
                        .padding(start = 8.dp)
                        .size(24.dp)
                        .graphicsLayer { rotationZ = rotation },
                    contentAlignment = Alignment.Center,
                ) {
                    DrawChevronDownIcon(color = chevronColor)
                }
            }
        }

        AndroidUIStyle.IOS -> {
            val dark = LocalCrossSwiftDark.current
            val rotation by animateFloatAsState(
                targetValue = if (expanded) 90f else 0f,
                animationSpec = spring(dampingRatio = 0.78f, stiffness = 420f),
                label = "iosDisclosureChevron",
            )
            val chevronColor = (if (dark) Color(0x99EBEBF5) else Color(0x993C3C43))
                .copy(alpha = if (enabled) 1f else 0.4f)
            Row(
                modifier = modifier
                    .fillMaxSize()
                    .clickable(enabled = enabled, onClick = onToggle),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Box(
                    modifier = Modifier
                        .size(16.dp)
                        .graphicsLayer { rotationZ = rotation },
                    contentAlignment = Alignment.Center,
                ) {
                    DrawChevronRightIcon(color = chevronColor)
                }
                Box(
                    modifier = Modifier.weight(1f).fillMaxHeight(),
                    contentAlignment = Alignment.CenterStart,
                ) {
                    labelContent()
                }
            }
        }
    }
}

// MARK: - DatePicker & TimePicker (Material 3 DatePicker / DatePickerDialog / TimePicker)

private fun epochSecondsToUtcMidnightMillis(epochSeconds: Double): Long {
    val localCal = Calendar.getInstance()
    localCal.timeInMillis = (epochSeconds * 1000.0).toLong()
    val utcCal = Calendar.getInstance(TimeZone.getTimeZone("UTC"))
    utcCal.clear()
    utcCal.set(
        localCal.get(Calendar.YEAR),
        localCal.get(Calendar.MONTH),
        localCal.get(Calendar.DAY_OF_MONTH),
        0,
        0,
        0,
    )
    return utcCal.timeInMillis
}

private fun mergeUtcDateMillisIntoEpochSeconds(utcDateMillis: Long, baseEpochSeconds: Double): Double {
    val utcCal = Calendar.getInstance(TimeZone.getTimeZone("UTC"))
    utcCal.timeInMillis = utcDateMillis
    val localCal = Calendar.getInstance()
    localCal.timeInMillis = (baseEpochSeconds * 1000.0).toLong()
    localCal.set(Calendar.YEAR, utcCal.get(Calendar.YEAR))
    localCal.set(Calendar.MONTH, utcCal.get(Calendar.MONTH))
    localCal.set(Calendar.DAY_OF_MONTH, utcCal.get(Calendar.DAY_OF_MONTH))
    return localCal.timeInMillis / 1000.0
}

private fun mergeLocalTimeIntoEpochSeconds(hour: Int, minute: Int, baseEpochSeconds: Double): Double {
    val localCal = Calendar.getInstance()
    localCal.timeInMillis = (baseEpochSeconds * 1000.0).toLong()
    localCal.set(Calendar.HOUR_OF_DAY, hour)
    localCal.set(Calendar.MINUTE, minute)
    localCal.set(Calendar.SECOND, 0)
    localCal.set(Calendar.MILLISECOND, 0)
    return localCal.timeInMillis / 1000.0
}

private fun formatDateLabel(epochSeconds: Double, compact: Boolean = false): String {
    val localCal = Calendar.getInstance()
    localCal.timeInMillis = (epochSeconds * 1000.0).toLong()
    if (compact) {
        return String.format(
            Locale.getDefault(),
            "%04d-%02d-%02d",
            localCal.get(Calendar.YEAR),
            localCal.get(Calendar.MONTH) + 1,
            localCal.get(Calendar.DAY_OF_MONTH),
        )
    }
    val date = Date((epochSeconds * 1000.0).toLong())
    return DateFormat.getDateInstance(DateFormat.MEDIUM, Locale.getDefault()).format(date)
}

private fun formatTimeLabel(epochSeconds: Double): String {
    val localCal = Calendar.getInstance()
    localCal.timeInMillis = (epochSeconds * 1000.0).toLong()
    return String.format(
        Locale.getDefault(),
        "%02d:%02d",
        localCal.get(Calendar.HOUR_OF_DAY),
        localCal.get(Calendar.MINUTE),
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun RenderDualStyleDatePicker(
    uiStyle: AndroidUIStyle,
    title: String,
    epochSeconds: Double,
    minEpochSeconds: Double?,
    maxEpochSeconds: Double?,
    components: String,
    styleName: String,
    enabled: Boolean,
    tint: Color?,
    modifier: Modifier,
    onDateChange: (Double) -> Unit,
) {
    val safeEpoch = if (epochSeconds > 1000.0) epochSeconds else System.currentTimeMillis() / 1000.0
    val showsDate = components != "hourAndMinute" && components != "time"
    val showsTime = components != "date"
    val isGraphical = styleName == "graphical"
    val accent = tint ?: MaterialTheme.colorScheme.primary

    var showDateDialog by remember { mutableStateOf(false) }
    var showTimeDialog by remember { mutableStateOf(false) }

    fun clampEpoch(candidate: Double): Double {
        var result = candidate
        if (minEpochSeconds != null && result < minEpochSeconds) result = minEpochSeconds
        if (maxEpochSeconds != null && result > maxEpochSeconds) result = maxEpochSeconds
        return result
    }

    val dateColors = DatePickerDefaults.colors(
        containerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
        titleContentColor = MaterialTheme.colorScheme.onSurfaceVariant,
        headlineContentColor = MaterialTheme.colorScheme.onSurface,
        weekdayContentColor = MaterialTheme.colorScheme.onSurfaceVariant,
        subheadContentColor = MaterialTheme.colorScheme.onSurfaceVariant,
        navigationContentColor = MaterialTheme.colorScheme.onSurface,
        yearContentColor = MaterialTheme.colorScheme.onSurface,
        currentYearContentColor = accent,
        selectedYearContentColor = contrastOn(accent),
        selectedYearContainerColor = accent,
        dayContentColor = MaterialTheme.colorScheme.onSurface,
        selectedDayContentColor = contrastOn(accent),
        selectedDayContainerColor = accent,
        todayContentColor = accent,
        todayDateBorderColor = accent,
    )

    if (isGraphical && showsDate) {
        val initialUtcMillis = remember(safeEpoch) { epochSecondsToUtcMidnightMillis(safeEpoch) }
        val pickerState = rememberDatePickerState(
            initialSelectedDateMillis = initialUtcMillis,
            initialDisplayedMonthMillis = initialUtcMillis,
        )
        LaunchedEffect(safeEpoch) {
            val target = epochSecondsToUtcMidnightMillis(safeEpoch)
            if (pickerState.selectedDateMillis != target) {
                pickerState.selectedDateMillis = target
            }
        }
        LaunchedEffect(pickerState.selectedDateMillis) {
            val selected = pickerState.selectedDateMillis ?: return@LaunchedEffect
            val currentUtc = epochSecondsToUtcMidnightMillis(safeEpoch)
            if (selected != currentUtc && enabled) {
                onDateChange(clampEpoch(mergeUtcDateMillisIntoEpochSeconds(selected, safeEpoch)))
            }
        }
        Surface(
            shape = MaterialTheme.shapes.large,
            color = MaterialTheme.colorScheme.surfaceContainerLow,
            modifier = modifier.fillMaxSize(),
        ) {
            DatePicker(
                state = pickerState,
                title = null,
                headline = null,
                showModeToggle = false,
                colors = dateColors,
            )
        }
        return
    }

    val dark = LocalCrossSwiftDark.current
    val chipBg = when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> MaterialTheme.colorScheme.surfaceContainerHigh
        AndroidUIStyle.IOS -> if (dark) Ios27Palette.FillTertiaryDark else Ios27Palette.FillTertiaryLight
    }
    val chipFg = when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> MaterialTheme.colorScheme.onSurface
        AndroidUIStyle.IOS -> if (dark) Color.White else Color.Black
    }
    val chipIconColor = when (uiStyle) {
        AndroidUIStyle.ANDROID_NATIVE -> readableAccentInk(accent, dark)
        AndroidUIStyle.IOS -> tint ?: Ios27Palette.SystemBlue
    }
    val chipShape = if (uiStyle == AndroidUIStyle.ANDROID_NATIVE) {
        RoundedCornerShape(10.dp)
    } else {
        RoundedCornerShape(8.dp)
    }

    val isDualChip = showsDate && showsTime
    val chipPadH = if (isDualChip) 7.dp else 10.dp
    val chipGap = if (isDualChip) 4.dp else 6.dp
    val chipTextStyle = if (isDualChip) {
        MaterialTheme.typography.labelMedium
    } else {
        MaterialTheme.typography.labelLarge
    }

    Row(
        modifier = modifier
            .fillMaxSize()
            .semantics { if (title.isNotEmpty()) contentDescription = title },
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(chipGap, Alignment.End),
    ) {
        if (showsDate) {
            Surface(
                shape = chipShape,
                color = chipBg,
                contentColor = chipFg,
                modifier = Modifier
                    .clip(chipShape)
                    .clickable(enabled = enabled) { showDateDialog = true },
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = chipPadH, vertical = 5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    DrawCalendarIcon(color = chipIconColor.copy(alpha = if (enabled) 1f else 0.38f))
                    Text(
                        text = formatDateLabel(safeEpoch, compact = isDualChip),
                        style = chipTextStyle,
                        color = chipFg.copy(alpha = if (enabled) 1f else 0.38f),
                        maxLines = 1,
                        softWrap = false,
                    )
                }
            }
        }

        if (showsTime) {
            Surface(
                shape = chipShape,
                color = chipBg,
                contentColor = chipFg,
                modifier = Modifier
                    .clip(chipShape)
                    .clickable(enabled = enabled) { showTimeDialog = true },
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = chipPadH, vertical = 5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    DrawClockIcon(color = chipIconColor.copy(alpha = if (enabled) 1f else 0.38f))
                    Text(
                        text = formatTimeLabel(safeEpoch),
                        style = chipTextStyle,
                        color = chipFg.copy(alpha = if (enabled) 1f else 0.38f),
                        maxLines = 1,
                        softWrap = false,
                    )
                }
            }
        }
    }

    if (showDateDialog) {
        val initialUtcMillis = epochSecondsToUtcMidnightMillis(safeEpoch)
        val datePickerState = rememberDatePickerState(
            initialSelectedDateMillis = initialUtcMillis,
            initialDisplayedMonthMillis = initialUtcMillis,
        )
        DatePickerDialog(
            onDismissRequest = { showDateDialog = false },
            colors = dateColors,
            confirmButton = {
                TextButton(
                    onClick = {
                        val picked = datePickerState.selectedDateMillis
                        if (picked != null) {
                            onDateChange(clampEpoch(mergeUtcDateMillisIntoEpochSeconds(picked, safeEpoch)))
                        }
                        showDateDialog = false
                    },
                ) {
                    Text("OK")
                }
            },
            dismissButton = {
                TextButton(onClick = { showDateDialog = false }) {
                    Text("Cancel")
                }
            },
        ) {
            DatePicker(
                state = datePickerState,
                colors = dateColors,
            )
        }
    }

    if (showTimeDialog) {
        val localCal = Calendar.getInstance().apply {
            timeInMillis = (safeEpoch * 1000.0).toLong()
        }
        val timePickerState = rememberTimePickerState(
            initialHour = localCal.get(Calendar.HOUR_OF_DAY),
            initialMinute = localCal.get(Calendar.MINUTE),
            is24Hour = true,
        )
        val timeColors = TimePickerDefaults.colors(
            clockDialColor = MaterialTheme.colorScheme.surfaceContainerHighest,
            selectorColor = accent,
            containerColor = MaterialTheme.colorScheme.surfaceContainerHigh,
            clockDialSelectedContentColor = contrastOn(accent),
            clockDialUnselectedContentColor = MaterialTheme.colorScheme.onSurface,
            timeSelectorSelectedContainerColor = lerp(
                MaterialTheme.colorScheme.surfaceContainerHigh,
                accent,
                if (dark) 0.28f else 0.16f,
            ),
            timeSelectorSelectedContentColor = readableAccentInk(accent, dark),
            timeSelectorUnselectedContainerColor = MaterialTheme.colorScheme.surfaceContainerHighest,
            timeSelectorUnselectedContentColor = MaterialTheme.colorScheme.onSurface,
        )
        Dialog(onDismissRequest = { showTimeDialog = false }) {
            Surface(
                shape = RoundedCornerShape(28.dp),
                color = MaterialTheme.colorScheme.surfaceContainerHigh,
                contentColor = MaterialTheme.colorScheme.onSurface,
                tonalElevation = 6.dp,
            ) {
                Column(
                    modifier = Modifier.padding(24.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Text(
                        text = title.ifEmpty { "Select time" },
                        style = MaterialTheme.typography.labelMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(bottom = 16.dp),
                    )
                    TimePicker(
                        state = timePickerState,
                        colors = timeColors,
                    )
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(top = 12.dp),
                        horizontalArrangement = Arrangement.End,
                    ) {
                        TextButton(onClick = { showTimeDialog = false }) {
                            Text("Cancel")
                        }
                        TextButton(
                            onClick = {
                                onDateChange(
                                    clampEpoch(
                                        mergeLocalTimeIntoEpochSeconds(
                                            timePickerState.hour,
                                            timePickerState.minute,
                                            safeEpoch,
                                        ),
                                    ),
                                )
                                showTimeDialog = false
                            },
                        ) {
                            Text("OK")
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Additional Crisp Material 3 Vector Glyphs

@Composable
private fun DrawMinusIcon(color: Color) {
    Canvas(modifier = Modifier.size(16.dp)) {
        val sw = 2.dp.toPx()
        drawLine(
            color = color,
            start = Offset(size.width * 0.2f, size.height * 0.5f),
            end = Offset(size.width * 0.8f, size.height * 0.5f),
            strokeWidth = sw,
            cap = StrokeCap.Round,
        )
    }
}

@Composable
private fun DrawPlusIcon(color: Color) {
    Canvas(modifier = Modifier.size(16.dp)) {
        val sw = 2.dp.toPx()
        drawLine(
            color = color,
            start = Offset(size.width * 0.2f, size.height * 0.5f),
            end = Offset(size.width * 0.8f, size.height * 0.5f),
            strokeWidth = sw,
            cap = StrokeCap.Round,
        )
        drawLine(
            color = color,
            start = Offset(size.width * 0.5f, size.height * 0.2f),
            end = Offset(size.width * 0.5f, size.height * 0.8f),
            strokeWidth = sw,
            cap = StrokeCap.Round,
        )
    }
}

@Composable
private fun DrawSearchIcon(color: Color, size: Dp = 18.dp) {
    Canvas(modifier = Modifier.size(size)) {
        val sw = 1.8.dp.toPx()
        val r = this.size.width * 0.28f
        val cx = this.size.width * 0.43f
        val cy = this.size.height * 0.43f
        drawCircle(color = color, radius = r, center = Offset(cx, cy), style = Stroke(sw))
        drawLine(
            color = color,
            start = Offset(cx + r * 0.72f, cy + r * 0.72f),
            end = Offset(this.size.width * 0.86f, this.size.height * 0.86f),
            strokeWidth = sw,
            cap = StrokeCap.Round,
        )
    }
}

@Composable
private fun DrawClearIcon(color: Color, size: Dp = 16.dp) {
    Canvas(modifier = Modifier.size(size)) {
        val sw = 1.8.dp.toPx()
        val p = this.size.width * 0.25f
        val q = this.size.width * 0.75f
        drawLine(color, Offset(p, p), Offset(q, q), sw, StrokeCap.Round)
        drawLine(color, Offset(q, p), Offset(p, q), sw, StrokeCap.Round)
    }
}

@Composable
private fun DrawChevronDownIcon(color: Color) {
    Canvas(modifier = Modifier.size(16.dp)) {
        val sw = 1.9.dp.toPx()
        drawLine(
            color,
            Offset(size.width * 0.22f, size.height * 0.36f),
            Offset(size.width * 0.5f, size.height * 0.66f),
            sw,
            StrokeCap.Round,
        )
        drawLine(
            color,
            Offset(size.width * 0.5f, size.height * 0.66f),
            Offset(size.width * 0.78f, size.height * 0.36f),
            sw,
            StrokeCap.Round,
        )
    }
}

@Composable
private fun DrawChevronRightIcon(color: Color) {
    Canvas(modifier = Modifier.size(14.dp)) {
        val sw = 1.9.dp.toPx()
        drawLine(
            color,
            Offset(size.width * 0.36f, size.height * 0.22f),
            Offset(size.width * 0.66f, size.height * 0.5f),
            sw,
            StrokeCap.Round,
        )
        drawLine(
            color,
            Offset(size.width * 0.66f, size.height * 0.5f),
            Offset(size.width * 0.36f, size.height * 0.78f),
            sw,
            StrokeCap.Round,
        )
    }
}

@Composable
private fun DrawCalendarIcon(color: Color) {
    Canvas(modifier = Modifier.size(15.dp)) {
        val sw = 1.5.dp.toPx()
        val w = size.width
        val h = size.height
        drawRoundRect(
            color = color,
            topLeft = Offset(w * 0.12f, h * 0.22f),
            size = Size(w * 0.76f, h * 0.66f),
            cornerRadius = CornerRadius(2.5.dp.toPx(), 2.5.dp.toPx()),
            style = Stroke(sw),
        )
        drawLine(color, Offset(w * 0.14f, h * 0.44f), Offset(w * 0.86f, h * 0.44f), sw)
        drawLine(color, Offset(w * 0.32f, h * 0.10f), Offset(w * 0.32f, h * 0.28f), sw, StrokeCap.Round)
        drawLine(color, Offset(w * 0.68f, h * 0.10f), Offset(w * 0.68f, h * 0.28f), sw, StrokeCap.Round)
    }
}

@Composable
private fun DrawClockIcon(color: Color) {
    Canvas(modifier = Modifier.size(15.dp)) {
        val sw = 1.5.dp.toPx()
        val r = size.minDimension * 0.40f
        val c = Offset(size.width * 0.5f, size.height * 0.5f)
        drawCircle(color = color, radius = r, center = c, style = Stroke(sw))
        drawLine(color, c, Offset(c.x, c.y - r * 0.55f), sw, StrokeCap.Round)
        drawLine(color, c, Offset(c.x + r * 0.45f, c.y + r * 0.15f), sw, StrokeCap.Round)
    }
}
