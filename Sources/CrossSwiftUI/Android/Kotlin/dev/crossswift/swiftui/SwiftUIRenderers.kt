package dev.crossswift.swiftui

import android.app.Activity
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDefaults
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.TimePickerDefaults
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
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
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
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.view.WindowCompat
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupProperties
import kotlinx.coroutines.launch
import kotlin.math.abs
import java.text.DateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

data class AlertActionItem(
    val title: String,
    val role: String,
    val enabled: Boolean,
    val actionId: Long = 0L,
)

// MARK: - Ambient MaterialTheme ColorScheme (for modal picker/sheet plumbing)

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

private object SwiftUIPalette {
    val SystemBlue = Color(0xFF007AFF)
    val SystemGreen = Color(0xFF34C759)
    val SystemRed = Color(0xFFFF3B30)
    val FillTertiaryLight = Color(0x1F767680)
    val FillTertiaryDark = Color(0x3D767680)
    val TrackOffLight = Color(0x33787880)
    val TrackOffDark = Color(0x5C787880)
    val GlassSurfaceLight = Color(0xA8FFFFFF)
    val GlassSurfaceDark = Color(0xB0242427)
    val AlertSurfaceLight = Color(0xF5F7F7FA)
    val AlertSurfaceDark = Color(0xF2242428)
    val AlertButtonLight = Color(0x14000000)
    val AlertButtonDark = Color(0x1FFFFFFF)

    fun specularRimBrush(dark: Boolean): Brush = Brush.verticalGradient(
        colors = if (dark) {
            listOf(Color.White.copy(alpha = 0.36f), Color.White.copy(alpha = 0.08f),
                Color.White.copy(alpha = 0.18f))
        } else {
            listOf(Color.White.copy(alpha = 0.96f), Color.White.copy(alpha = 0.24f),
                Color.White.copy(alpha = 0.64f))
        },
    )
}

@Composable
private fun Modifier.liquidGlass(
    shape: Shape,
    dark: Boolean,
    elevation: Dp = 8.dp,
    fillOverride: Color? = null,
    window: Boolean = false,
): Modifier {
    val source = if (window) LocalWindowSource.current else LocalGlassSource.current
    controlMaterial(shape, dark, source = source)?.let { return this.then(it).clip(shape) }
    val backdrop = LocalGlassBackdrop.current
    val fill = fillOverride ?: if (dark) SwiftUIPalette.GlassSurfaceDark else SwiftUIPalette.GlassSurfaceLight
    return this
        .shadow(
            elevation = elevation,
            shape = shape,
            ambientColor = Color.Black.copy(alpha = if (dark) 0.50f else 0.14f),
            spotColor = Color.Black.copy(alpha = if (dark) 0.55f else 0.16f),
        )
        .clip(shape)
        .glassBackdrop(backdrop, 12.dp)
        .background(fill)
        .border(width = 0.85.dp, brush = SwiftUIPalette.specularRimBrush(dark), shape = shape)
}

// MARK: - Switch / Toggle (iOS 27 Elongated Pill Thumb)

@Composable
internal fun RenderSwitch(
    checked: Boolean,
    enabled: Boolean,
    tint: Color?,
    modifier: Modifier,
    onCheckedChange: (Boolean) -> Unit,
) {
    val dark = LocalCrossSwiftDark.current
    val activeColor = tint ?: SwiftUIPalette.SystemGreen
    LocalGlassRenderer.current?.let {
        it.Toggle(checked, enabled, activeColor, dark, modifier, onCheckedChange)
        return
    }
    val interactionSource = remember { MutableInteractionSource() }
    val pressed by interactionSource.collectIsPressedAsState()
    val inactiveColor = if (dark) SwiftUIPalette.TrackOffDark else SwiftUIPalette.TrackOffLight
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

// MARK: - Slider (iOS 27 Capsule Track + Elongated Liquid Glass Pill Thumb)

@Composable
internal fun RenderSlider(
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
    LocalGlassRenderer.current?.let {
        it.Slider(value, minValue, maxValue, stepValue, enabled, tint ?: SwiftUIPalette.SystemBlue,
            dark, modifier, onValueChange)
        return
    }
    val span = (maxValue - minValue).coerceAtLeast(1e-6)
    if (!enabled) {
        // Disabled sliders must not keep a pointer-input node: hidden overlays
        // (`.allowsHitTesting(false)`) were still swallowing taps on controls
        // beneath them. Render the disabled track without any gestures.
        val fraction = ((value - minValue) / span).coerceIn(0.0, 1.0).toFloat()
        val trackColor = if (dark) Color(0x40FFFFFF) else Color(0x22787880)
        val progress = (tint ?: SwiftUIPalette.SystemBlue).copy(alpha = 0.35f)
        Canvas(modifier = modifier.fillMaxSize()) {
            val centerY = size.height / 2f
            val thickness = 6.dp.toPx()
            val inset = (thickness / 2f).coerceAtMost(size.width / 2f)
            val start = Offset(inset, centerY)
            val end = Offset(size.width - inset, centerY)
            drawLine(trackColor, start, end, thickness, StrokeCap.Round)
            if (fraction > 0f) {
                drawLine(progress, start, Offset(inset + (end.x - inset) * fraction, centerY),
                    thickness, StrokeCap.Round)
            }
        }
        return
    }
    var localValue by remember(value) { mutableFloatStateOf(value.toFloat()) }
    var isDragging by remember { mutableStateOf(false) }
    val displayValue = if (isDragging) localValue else value.toFloat()

    val activeColor = tint ?: SwiftUIPalette.SystemBlue
    val inactiveColor = if (dark) Color(0x40FFFFFF) else Color(0x22787880)
    var trackWidthPx by remember { mutableFloatStateOf(1f) }
    val fraction = ((displayValue - minValue.toFloat()) / span.toFloat()).coerceIn(0f, 1f)
    val thumbExpand by animateFloatAsState(
        targetValue = if (isDragging) 1.09f else 1f,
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
            .pointerInput(minValue, maxValue, stepValue) {
                detectTapGestures { offset ->
                    val next = valueAtX(offset.x)
                    localValue = next.toFloat()
                    onValueChange(next, true)
                }
            }
            .pointerInput(minValue, maxValue, stepValue) {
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
            val thumbH = 24.dp.toPx() * thumbExpand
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
                topLeft = Offset(0f, centerY - trackHeight / 2f),
                size = Size(size.width, trackHeight),
                cornerRadius = CornerRadius(trackHeight / 2f, trackHeight / 2f),
            )
            // Active capsule track
            drawRoundRect(
                color = activeColor,
                topLeft = Offset(0f, centerY - trackHeight / 2f),
                size = Size(thumbCenterX.coerceIn(0f, size.width), trackHeight),
                cornerRadius = CornerRadius(trackHeight / 2f, trackHeight / 2f),
            )

            val thumbLeft = thumbCenterX - halfThumbW
            val thumbTop = centerY - thumbH / 2f
            val thumbCR = CornerRadius(thumbH / 2f, thumbH / 2f)

            // Soft drop shadow
            drawRoundRect(
                color = Color.Black.copy(alpha = 0.18f),
                topLeft = Offset(thumbLeft, thumbTop + 1.8.dp.toPx()),
                size = Size(thumbW, thumbH),
                cornerRadius = thumbCR,
            )
            // Elongated white Liquid Glass pill thumb
            drawRoundRect(
                color = Color.White,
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

// MARK: - Segmented Control (iOS 27 Full Capsule)

@Composable
internal fun RenderSegmentedControl(
    items: List<String>,
    selectedIndex: Int,
    enabled: Boolean,
    modifier: Modifier,
    onSelect: (Int) -> Unit,
) {
    if (items.isEmpty()) return
    val dark = LocalCrossSwiftDark.current
    val textColor = if (dark) Color.White else Color.Black
    val segmentLabel: @Composable (Int, Boolean) -> Unit = { index, selected ->
        Text(
            text = items[index],
            color = textColor.copy(alpha = if (enabled) 1f else 0.4f),
            fontSize = 14.sp,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(horizontal = 8.dp),
        )
    }
    LocalGlassRenderer.current?.let {
        it.SegmentedControl(items.size, selectedIndex, enabled, dark, modifier, onSelect, segmentLabel)
        return
    }
    val trackBg = if (dark) SwiftUIPalette.FillTertiaryDark else SwiftUIPalette.FillTertiaryLight
    val thumbBg = if (dark) Color(0xFF636366) else Color.White
    val dividerColor = if (dark) Color(0x33FFFFFF) else Color(0x20000000)

    Row(
        modifier = modifier
            .fillMaxSize()
            .clip(CircleShape)
            .background(trackBg)
            .padding(3.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        items.forEachIndexed { index, _ ->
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
                                .border(0.6.dp, SwiftUIPalette.specularRimBrush(dark), CircleShape)
                        } else {
                            Modifier.clip(CircleShape)
                        }
                    )
                    .clickable(enabled = enabled) { onSelect(index) },
                contentAlignment = Alignment.Center,
            ) {
                segmentLabel(index, selected)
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

// MARK: - Stepper (iOS 27 Full Capsule)

@Composable
internal fun RenderStepper(
    enabled: Boolean,
    modifier: Modifier,
    onStep: (Int) -> Unit,
) {
    val dark = LocalCrossSwiftDark.current
    val bg = if (dark) SwiftUIPalette.FillTertiaryDark else SwiftUIPalette.FillTertiaryLight
    val fg = (if (dark) Color.White else Color.Black).copy(alpha = if (enabled) 1f else 0.35f)
    val div = if (dark) Color(0x33FFFFFF) else Color(0x22000000)

    Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.CenterEnd) {
        Row(
            modifier = Modifier
                .size(width = 96.dp, height = 34.dp)
                .then(controlMaterial(CircleShape, dark, interactive = enabled)
                    ?: Modifier.background(bg).border(0.6.dp, SwiftUIPalette.specularRimBrush(dark), CircleShape))
                .clip(CircleShape),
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

// MARK: - Semantic Button (iOS 27 Full Capsule + Press Flex)

@Composable
internal fun RenderButton(
    title: String,
    styleName: String,
    role: String,
    tint: Color?,
    textColorOverride: Color,
    height: Float,
    enabled: Boolean,
    modifier: Modifier,
    onClick: () -> Unit,
) {
    val isDestructive = role == "destructive"
    val dark = LocalCrossSwiftDark.current
    val interactionSource = remember { MutableInteractionSource() }
    val pressed by interactionSource.collectIsPressedAsState()
    val pressScale by animateFloatAsState(
        targetValue = if (pressed && enabled) 0.96f else 1f,
        animationSpec = spring(dampingRatio = 0.72f, stiffness = 500f),
        label = "ios27ButtonPress",
    )
    val accent = when {
        isDestructive -> SwiftUIPalette.SystemRed
        tint != null -> tint
        else -> SwiftUIPalette.SystemBlue
    }
    val isBorderless = styleName == "borderless" || styleName == "link" || styleName == "plain"
    val isFilled = styleName == "borderedProminent" || styleName == "filled"
    val isTinted = styleName == "tinted" || (styleName == "bordered" && tint != null && !isDestructive)

    val (bgColor, fgColor) = when {
        isFilled -> accent to Color.White
        isTinted -> accent.copy(alpha = 0.16f) to accent
        isBorderless -> Color.Transparent to (
            if (styleName == "plain" && textColorOverride != Color.Unspecified && !isDestructive) textColorOverride else accent
        )
        else -> (if (dark) SwiftUIPalette.FillTertiaryDark else SwiftUIPalette.FillTertiaryLight) to accent
    }
    val material = if (isBorderless) null else controlMaterial(
        CircleShape, dark, bgColor.takeIf { enabled && (isFilled || isTinted) },
        prominent = enabled && isFilled, interactive = enabled,
    )
    val effectiveBg = when {
        enabled && pressed && isFilled -> bgColor.copy(alpha = bgColor.alpha * 0.80f)
        enabled && pressed && isTinted -> accent.copy(alpha = 0.28f)
        enabled && pressed && !isBorderless -> bgColor.copy(alpha = if (dark) 0.36f else 0.24f)
        enabled || isBorderless -> bgColor
        dark -> SwiftUIPalette.FillTertiaryDark
        else -> SwiftUIPalette.FillTertiaryLight
    }
    val effectiveFg = when {
        !enabled -> if (dark) Color(0x66EBEBF5) else Color(0x553C3C43)
        pressed && isBorderless -> fgColor.copy(alpha = fgColor.alpha * 0.65f)
        else -> fgColor
    }

    Box(
        modifier = modifier
            .fillMaxSize()
            .graphicsLayer {
                scaleX = pressScale
                scaleY = pressScale
            }
            .clip(CircleShape)
            .then(material ?: Modifier.background(effectiveBg))
            .then(
                if (!isBorderless && enabled && material == null) {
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
            .padding(horizontal = if (height <= 24f) 2.dp else 4.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = title,
            color = effectiveFg,
            fontSize = when {
                height <= 20f -> 11.sp
                height <= 24f -> 12.sp
                else -> 15.sp
            },
            fontWeight = if (isFilled || isTinted) FontWeight.SemiBold else FontWeight.Medium,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

// MARK: - TextField (iOS 27 Input + Native IME Editing Core)

private fun resolveComposeKeyboardType(name: String?, secure: Boolean): KeyboardType {
    if (secure) {
        return when (name) {
            "numberPad", "asciiCapableNumberPad" -> KeyboardType.NumberPassword
            else -> KeyboardType.Password
        }
    }
    return when (name) {
        "numberPad", "asciiCapableNumberPad" -> KeyboardType.Number
        "decimalPad" -> KeyboardType.Decimal
        "phonePad", "namePhonePad" -> KeyboardType.Phone
        "emailAddress" -> KeyboardType.Email
        "url", "webSearch" -> KeyboardType.Uri
        "asciiCapable" -> KeyboardType.Ascii
        "numbersAndPunctuation", "twitter", "default", null -> KeyboardType.Text
        else -> KeyboardType.Text
    }
}

private fun resolveComposeCapitalization(name: String?, keyboardType: String?, secure: Boolean): KeyboardCapitalization {
    return when (name) {
        "never" -> KeyboardCapitalization.None
        "words" -> KeyboardCapitalization.Words
        "sentences" -> KeyboardCapitalization.Sentences
        "characters" -> KeyboardCapitalization.Characters
        else -> when {
            secure || keyboardType == "emailAddress" || keyboardType == "url" -> KeyboardCapitalization.None
            else -> KeyboardCapitalization.Unspecified
        }
    }
}

@Composable
internal fun RenderTextField(
    dark: Boolean,
    text: String,
    placeholder: String?,
    secure: Boolean,
    multiline: Boolean = false,
    keyboardType: String? = null,
    autocapitalization: String? = null,
    plain: Boolean = false,
    enabled: Boolean,
    textColor: Color,
    textStyle: TextStyle,
    modifier: Modifier,
    onValueChange: (String) -> Unit,
    submitLabel: String?,
    boundFocus: Boolean?,
    onFocusChange: (Boolean) -> Unit,
    onSubmit: (() -> Unit)? = null,
) {
    val visualTransformation = if (secure && !multiline) PasswordVisualTransformation() else VisualTransformation.None
    val resolvedKbType = resolveComposeKeyboardType(keyboardType, secure && !multiline)
    val resolvedCap = resolveComposeCapitalization(autocapitalization, keyboardType, secure && !multiline)
    val requester = remember { FocusRequester() }
    val manager = LocalFocusManager.current
    val keyboardController = LocalSoftwareKeyboardController.current
    val hostContext = LocalContext.current
    var focused by remember { mutableStateOf(false) }
    LaunchedEffect(boundFocus, enabled) {
        if (boundFocus == true && enabled && !focused) requester.requestFocus()
        if (boundFocus == false && focused) {
            manager.clearFocus()
            keyboardController?.hide()
            val window = (hostContext as? Activity)?.window
            if (window != null) {
                WindowCompat.getInsetsController(window, window.decorView)
                    .hide(WindowInsetsCompat.Type.ime())
            }
        }
    }
    // An unbound editor otherwise keeps Swift's keyboard accessory mounted after Back.
    if (focused && boundFocus == null) {
        val visible = WindowInsets.ime.getBottom(LocalDensity.current) > 0
        var presented by remember { mutableStateOf(false) }
        LaunchedEffect(visible) {
            if (visible) presented = true else if (presented) manager.clearFocus()
        }
    }
    val editorModifier = modifier.focusRequester(requester).onFocusChanged { state ->
        if (focused != state.isFocused) {
            focused = state.isFocused
            onFocusChange(focused)
        }
    }
    val action = when (submitLabel) {
        "next", "continue" -> ImeAction.Next
        "search" -> ImeAction.Search
        "send" -> ImeAction.Send
        "go", "join", "route" -> ImeAction.Go
        "return" -> ImeAction.Default
        "done" -> ImeAction.Done
        else -> if (multiline) ImeAction.Default else ImeAction.Done
    }
    val keyboardOptions = KeyboardOptions(
        capitalization = resolvedCap,
        keyboardType = resolvedKbType,
        imeAction = action,
    )
    val keyboardActions = KeyboardActions(
        onNext = {
            onSubmit?.invoke()
            if (boundFocus == null) defaultKeyboardAction(ImeAction.Next)
        },
        onDone = { keyboardController?.hide(); onSubmit?.invoke() },
        onGo = { onSubmit?.invoke() },
        onSend = { onSubmit?.invoke() },
        onSearch = { onSubmit?.invoke() },
    )
    if (plain) {
        RenderPlainTextField(
            dark = dark,
            text = text,
            placeholder = placeholder,
            multiline = multiline,
            enabled = enabled,
            textColor = textColor,
            textStyle = textStyle,
            modifier = editorModifier,
            visualTransformation = visualTransformation,
            keyboardOptions = keyboardOptions,
            keyboardActions = keyboardActions,
            onValueChange = onValueChange,
        )
        return
    }
    val resolvedTextColor = if (textColor != Color.Unspecified) textColor else if (dark) Color.White else Color.Black
    val placeholderColor = if (dark) Color(0x88EBEBF5) else Color(0x783C3C43)
    val shape = RoundedCornerShape(6.dp)

    Box(
        modifier = editorModifier
            .fillMaxSize()
            .clip(shape)
            .then(controlMaterial(shape, dark) ?: Modifier.border(
                0.6.dp, if (dark) Color(0x3DFFFFFF) else Color(0x26000000), shape))
            .padding(horizontal = 6.dp, vertical = if (multiline) 5.dp else 0.dp),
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
            cursorBrush = SolidColor(SwiftUIPalette.SystemBlue),
            visualTransformation = visualTransformation,
            keyboardOptions = keyboardOptions,
            keyboardActions = keyboardActions,
            modifier = if (multiline) Modifier.fillMaxSize() else Modifier.fillMaxWidth(),
        )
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
    // Compare the binding with the edit it was composed against. A newer IME
    // edit may already have arrived by the time this effect is dispatched.
    val dispatchedAtRender = lastDispatched
    LaunchedEffect(text) {
        if (lastDispatched == dispatchedAtRender && text != value.text && text != dispatchedAtRender) {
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
    cursorColor: Color = SwiftUIPalette.SystemBlue,
    modifier: Modifier,
    visualTransformation: VisualTransformation,
    keyboardOptions: KeyboardOptions,
    keyboardActions: KeyboardActions,
    onValueChange: (String) -> Unit,
) {
    val resolvedTextColor = if (textColor != Color.Unspecified) textColor else if (dark) Color.White else Color.Black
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

// MARK: - ProgressView & ActivityIndicator (iOS 27)

@Composable
internal fun RenderLinearProgress(
    progress: Double,
    tint: Color?,
    modifier: Modifier,
) {
    val clamped = progress.toFloat().coerceIn(0f, 1f)
    val dark = LocalCrossSwiftDark.current
    val active = tint ?: SwiftUIPalette.SystemBlue
    val track = if (dark) Color(0x33FFFFFF) else Color(0x1F767680)
    if (LocalGlassRenderer.current != null) {
        Box(modifier.fillMaxSize(), contentAlignment = Alignment.CenterStart) {
            Box(Modifier.fillMaxWidth().height(6.dp).then(controlMaterial(CircleShape, dark) ?: Modifier))
            if (clamped > 0f) Box(Modifier.fillMaxWidth(clamped).height(6.dp)
                .then(controlMaterial(CircleShape, dark, active, prominent = true) ?: Modifier))
        }
        return
    }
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

@Composable
internal fun RenderCircularProgress(
    tint: Color?,
    modifier: Modifier,
) {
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
    Canvas(modifier = modifier.fillMaxSize().then(controlMaterial(CircleShape, dark) ?: Modifier)) {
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

// MARK: - Navigation Bar (iOS 27 Floating Circular Liquid Glass Back Button + Large/Inline Modes)

@Composable
internal fun NavigationLargeTitle(title: String, modifier: Modifier) {
    Box(
        modifier = modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp),
        contentAlignment = Alignment.BottomStart,
    ) {
        Text(
            text = title,
            color = if (LocalCrossSwiftDark.current) Color.White else Color.Black,
            fontSize = 34.sp,
            fontWeight = FontWeight.Bold,
            letterSpacing = (-0.4).sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
internal fun RenderNavigationBar(
    title: String,
    titleInset: Dp,
    titleDisplayMode: String = "inline",
    topSystemBarInset: Dp = 0.dp,
    startSystemBarInset: Dp = 0.dp,
    endSystemBarInset: Dp = 0.dp,
    modifier: Modifier,
    leadingContent: (@Composable () -> Unit)? = null,
    principalContent: (@Composable () -> Unit)? = null,
    actionsContent: (@Composable () -> Unit)? = null,
) {
    val dark = LocalCrossSwiftDark.current
    val fg = if (dark) Color.White else Color.Black
    val isLarge = titleDisplayMode == "large"

    Column(
        modifier = modifier
            .fillMaxSize()
            .background(Color.Transparent)
            .padding(
                top = topSystemBarInset,
                start = startSystemBarInset,
                end = endSystemBarInset,
            ),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .then(if (isLarge) Modifier.height(56.dp) else Modifier.fillMaxHeight())
                .padding(horizontal = 16.dp),
        ) {
            if (leadingContent != null) {
                Box(modifier = Modifier.align(Alignment.CenterStart)) {
                    leadingContent()
                }
            }

            if (principalContent != null) {
                Box(
                    modifier = Modifier.align(Alignment.Center).padding(horizontal = titleInset),
                    contentAlignment = Alignment.Center,
                ) {
                    principalContent()
                }
            } else if (!isLarge && title.isNotEmpty()) {
                Text(
                    text = title,
                    color = fg,
                    fontSize = 17.sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier
                        .align(Alignment.Center)
                        .padding(horizontal = titleInset),
                )
            }

            if (actionsContent != null) {
                Row(
                    modifier = Modifier.align(Alignment.CenterEnd),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    actionsContent()
                }
            }
        }

        if (isLarge && title.isNotEmpty()) {
            NavigationLargeTitle(title, Modifier.weight(1f))
        }
    }
}

// MARK: - Tab Bar (iOS 27 Floating Liquid Glass Pill)

@Composable
internal fun RenderTabBar(
    glass: GlassPage?,
    enabled: Boolean,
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
    val dark = LocalCrossSwiftDark.current
    val accent = tint ?: SwiftUIPalette.SystemBlue
    val pillBg = if (dark) Color(0x66000000) else Color(0x13000000)
    val inactiveFg = if (dark) Color.White else Color.Black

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
        val label: @Composable (Int, Boolean) -> Unit = { index, highlighted ->
            val color by animateColorAsState(
                if (highlighted) accent else inactiveFg, tween(180), label = "tabInk",
            )
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                RenderVectorIconGlyph(
                    icon = itemIconVectors.getOrNull(index),
                    fallbackName = itemIcons.getOrNull(index) ?: "",
                    color = color,
                    size = 24.dp,
                )
                Spacer(Modifier.height(1.dp))
                Text(
                    text = items[index],
                    color = color,
                    style = TextStyle(fontSize = 11.sp, lineHeight = 13.sp),
                    fontWeight = if (highlighted) FontWeight.SemiBold else FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        if (glass != null) {
            glass.TabBar(items.size, selectedIndex, dark, enabled, onSelect, label)
        } else {
            Row(
                Modifier.fillMaxSize()
                    .liquidGlass(shape = CircleShape, dark = dark, elevation = 12.dp)
                    .padding(5.dp)
                    .selectableGroup(),
            ) {
                items.indices.forEach { index ->
                    val selected = index == selectedIndex
                    val fill by animateColorAsState(
                        if (selected) pillBg else Color.Transparent, tween(180), label = "tabSelection",
                    )
                    Box(
                        Modifier.weight(1f).fillMaxHeight().clip(CircleShape).background(fill)
                            .then(
                                if (selected) Modifier.border(0.6.dp, SwiftUIPalette.specularRimBrush(dark), CircleShape)
                                else Modifier
                            )
                            .selectable(selected, enabled, Role.Tab) { onSelect(index) },
                        contentAlignment = Alignment.Center,
                    ) { label(index, selected) }
                }
            }
        }
    }
}

// MARK: - Alert Dialog (iOS 27 Liquid Glass Modal)

@Composable
internal fun RenderAlert(
    title: String,
    message: String,
    actions: List<AlertActionItem>,
    onAction: (Int) -> Unit,
    onDismiss: () -> Unit,
) {
    val dark = LocalCrossSwiftDark.current
    val surface = if (dark) SwiftUIPalette.AlertSurfaceDark else SwiftUIPalette.AlertSurfaceLight
    val btnFill = if (dark) SwiftUIPalette.AlertButtonDark else SwiftUIPalette.AlertButtonLight
    val titleColor = if (dark) Color.White else Color.Black
    val msgColor = if (dark) Color(0xCCEBEBF5) else Color(0xB83C3C43)
    val sideBySide = actions.size == 2 && actions.all { it.title.length <= 14 }
    val shape = RoundedCornerShape(28.dp)

    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        val window = (LocalView.current.parent as? DialogWindowProvider)?.window
        val blurPx = with(LocalDensity.current) { 10.dp.roundToPx() }
        LaunchedEffect(window, blurPx) {
            window?.setDimAmount(0.18f)
            if (window != null && android.os.Build.VERSION.SDK_INT >= 31) {
                window.addFlags(android.view.WindowManager.LayoutParams.FLAG_BLUR_BEHIND)
                window.attributes = window.attributes.apply { blurBehindRadius = blurPx }
            }
        }
        Box(
            modifier = Modifier
                .widthIn(min = 276.dp, max = 316.dp)
                .liquidGlass(shape = shape, dark = dark, elevation = 24.dp, fillOverride = surface, window = true)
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
                        // Reorder the visual pair only. Swift dispatches by the original index.
                        actions.indices.sortedBy { actions[it].role != "cancel" }.forEach { idx ->
                            IosAlertPillButton(
                                action = actions[idx],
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
        action.role == "destructive" -> SwiftUIPalette.SystemRed
        else -> SwiftUIPalette.SystemBlue
    }
    Box(
        modifier = modifier
            .height(44.dp)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .clip(CircleShape)
            .then(controlMaterial(CircleShape, dark, source = LocalWindowSource.current)
                ?: Modifier.background(fill).border(0.6.dp, SwiftUIPalette.specularRimBrush(dark), CircleShape))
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
            fontWeight = FontWeight.Medium,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

// MARK: - Crisp Built-In Glyphs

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

// MARK: - Divider (iOS 27 Hairline)

@Composable
internal fun RenderDivider(modifier: Modifier) {
    val dark = LocalCrossSwiftDark.current
    val color = if (dark) Color(0x28FFFFFF) else Color(0x1E3C3C43)
    Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        HorizontalDivider(thickness = 0.5.dp, color = color)
    }
}

// MARK: - Checkbox (iOS 27 Circular Checkmark)

@Composable
internal fun RenderCheckbox(
    checked: Boolean,
    enabled: Boolean,
    tint: Color?,
    modifier: Modifier,
    onCheckedChange: (Boolean) -> Unit,
) {
    val dark = LocalCrossSwiftDark.current
    val accent = tint ?: SwiftUIPalette.SystemBlue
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
        val glass = controlMaterial(CircleShape, dark, accent.takeIf { checked }, checked, enabled)
        Canvas(modifier = Modifier.size(22.dp).then(glass ?: Modifier)) {
            if (checked) {
                if (glass == null) drawCircle(color = accent.copy(alpha = if (enabled) 1f else 0.4f))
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

// MARK: - Menu / Picker(.menu) (iOS 27 Inline Selection + Menu Popup)

@Composable
internal fun RenderMenu(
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
    val dark = LocalCrossSwiftDark.current
    val accent = tint ?: SwiftUIPalette.SystemBlue
    val ink = if (enabled) accent else if (dark) Color(0x99EBEBF5) else Color(0x993C3C43)

    Box(modifier = modifier.fillMaxSize(), contentAlignment = Alignment.CenterEnd) {
        Row(
            modifier = Modifier.fillMaxHeight()
                .then(controlMaterial(CircleShape, dark, interactive = enabled) ?: Modifier)
                .clickable(enabled = enabled) { expanded = true },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Text(
                text = displayTitle,
                color = ink,
                fontSize = 17.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false),
            )
            Canvas(Modifier.size(10.dp, 16.dp)) {
                val sw = 1.6.dp.toPx()
                for (direction in listOf(-1f, 1f)) {
                    val tip = Offset(center.x, center.y + direction * 6.dp.toPx())
                    val y = center.y + direction * 2.dp.toPx()
                    drawLine(ink, Offset(1.dp.toPx(), y), tip, sw, StrokeCap.Round)
                    drawLine(ink, tip, Offset(size.width - 1.dp.toPx(), y), sw, StrokeCap.Round)
                }
            }
        }

        DropdownMenu(
            expanded = expanded,
            onDismissRequest = { expanded = false },
            modifier = controlMaterial(RoundedCornerShape(18.dp), dark, source = LocalWindowSource.current) ?: Modifier,
            containerColor = if (LocalGlassRenderer.current != null) Color.Transparent
                else if (dark) SwiftUIPalette.AlertSurfaceDark else SwiftUIPalette.AlertSurfaceLight,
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

// MARK: - Wheel Picker (iOS 27 3D Drum Wheel)

@Composable
internal fun RenderWheelPicker(
    items: List<String>,
    selectedIndex: Int,
    enabled: Boolean,
    modifier: Modifier,
    onSelect: (Int) -> Unit,
) {
    if (items.isEmpty()) return
    val dark = LocalCrossSwiftDark.current
    val safeSelected = selectedIndex.coerceIn(0, items.lastIndex)
    val itemHeightDp = 32.dp
    val listState = rememberLazyListState(initialFirstVisibleItemIndex = safeSelected)
    val scope = rememberCoroutineScope()
    var containerHeightDp by remember { mutableStateOf(180.dp) }
    val density = LocalDensity.current

    LaunchedEffect(safeSelected) {
        if (!listState.isScrollInProgress && listState.firstVisibleItemIndex != safeSelected) {
            listState.animateScrollToItem(safeSelected)
        }
    }

    LaunchedEffect(listState.isScrollInProgress) {
        if (!listState.isScrollInProgress && enabled) {
            val layoutInfo = listState.layoutInfo
            val viewportCenter = (layoutInfo.viewportStartOffset + layoutInfo.viewportEndOffset) / 2
            val closest = layoutInfo.visibleItemsInfo.minByOrNull { info ->
                abs((info.offset + info.size / 2) - viewportCenter)
            }
            if (closest != null) {
                val targetIdx = closest.index.coerceIn(0, items.lastIndex)
                listState.animateScrollToItem(targetIdx)
                if (targetIdx != safeSelected) {
                    onSelect(targetIdx)
                }
            }
        }
    }

    val highlightColor = if (dark) Color(0x1EFFFFFF) else Color(0x0E000000)
    val textColor = if (dark) Color.White else Color.Black
    val verticalPad = ((containerHeightDp - itemHeightDp) / 2).coerceAtLeast(0.dp)

    Box(
        modifier = modifier
            .fillMaxSize()
            .onSizeChanged { sz ->
                if (sz.height > 0) {
                    containerHeightDp = with(density) { sz.height.toDp() }
                }
            },
        contentAlignment = Alignment.Center,
    ) {
        // Center selection pill
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(itemHeightDp)
                .clip(CircleShape)
                .then(controlMaterial(CircleShape, dark) ?: Modifier.background(highlightColor)),
        )

        LazyColumn(
            state = listState,
            userScrollEnabled = enabled,
            contentPadding = PaddingValues(vertical = verticalPad),
            modifier = Modifier.fillMaxSize(),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            itemsIndexed(items) { idx, label ->
                val layoutInfo = listState.layoutInfo
                val viewportCenter = (layoutInfo.viewportStartOffset + layoutInfo.viewportEndOffset) / 2f
                val itemInfo = layoutInfo.visibleItemsInfo.firstOrNull { it.index == idx }
                val normalizedDistance = if (itemInfo != null && itemInfo.size > 0) {
                    val itemCenter = itemInfo.offset + itemInfo.size / 2f
                    ((itemCenter - viewportCenter) / itemInfo.size.toFloat()).coerceIn(-3f, 3f)
                } else {
                    (idx - safeSelected).toFloat().coerceIn(-3f, 3f)
                }
                val absDist = abs(normalizedDistance)
                val rowAlpha = (1f - absDist * 0.82f).coerceIn(0.06f, 1f)
                val rowScale = (1f - absDist * 0.10f).coerceIn(0.82f, 1f)
                val rotX = (-normalizedDistance * 16f).coerceIn(-48f, 48f)

                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(itemHeightDp)
                        .graphicsLayer {
                            alpha = rowAlpha
                            scaleX = rowScale
                            scaleY = rowScale
                            rotationX = rotX
                        }
                        .clickable(enabled = enabled) {
                            scope.launch { listState.animateScrollToItem(idx) }
                            if (idx != safeSelected) {
                                onSelect(idx)
                            }
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = label,
                        color = textColor,
                        fontSize = 21.sp,
                        fontWeight = FontWeight.Normal,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

// MARK: - Sheet (iOS 27 Sheet Presentation with Detents, Drag Indicator & Full-Screen Cover)

@Composable
internal fun RenderFullScreenCover(
    dark: Boolean = LocalCrossSwiftDark.current,
    onDismiss: () -> Unit,
    content: @Composable () -> Unit,
) {
    val containerColor = if (dark) Color(0xFF1C1C1E) else Color(0xFFF2F2F7)
    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false,
        ),
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(containerColor)
                // This edge-to-edge dialog uses its own window coordinates.
                .windowInsetsPadding(WindowInsets.safeDrawing),
        ) {
            content()
        }
    }
}

// Expand before the list scrolls. In the opposite direction the list consumes
// the drag until it reaches its first row, then yields the remainder to the sheet.
private class SheetDrag(
    private val index: Int,
    private val count: Int,
    private val density: Float,
    private val resize: (Float, Boolean) -> Unit,
    private val select: (Int) -> Unit,
    private val dismiss: () -> Unit,
) : NestedScrollConnection {
    var delta by mutableFloatStateOf(0f)
        private set
    private val canGrow get() = index >= 0 && index + 1 < count

    fun move(pixels: Float) {
        val next = delta + pixels / density
        val value = if (canGrow) next else next.coerceAtLeast(0f)
        if (value == delta) return
        delta = value
        if (count > 1) resize(value, false)
    }

    fun cancel() {
        if (delta != 0f && count > 1) resize(0f, true)
        delta = 0f
    }

    fun finish(velocityY: Float) {
        // Project a short flick in points, but never dismiss on velocity alone.
        val projected = delta + (velocityY / density * 0.12f).coerceIn(-60f, 60f)
        when {
            delta < -8f && projected < -32f && canGrow -> select(index + 1)
            delta > 8f && projected > 32f && index > 0 -> select(index - 1)
            delta > 80f && projected > 32f && index <= 0 -> dismiss()
            else -> cancel()
        }
        delta = 0f
    }

    override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
        if (source != NestedScrollSource.UserInput) return Offset.Zero
        if (delta == 0f && !(available.y < 0 && canGrow)) return Offset.Zero
        val previous = delta
        move(available.y)
        return Offset(0f, (delta - previous) * density)
    }

    override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
        if (source != NestedScrollSource.UserInput || available.y <= 0f) return Offset.Zero
        move(available.y)
        return Offset(0f, available.y)
    }

    override suspend fun onPreFling(available: Velocity): Velocity {
        if (delta == 0f) return Velocity.Zero
        finish(available.y)
        return Velocity(0f, available.y)
    }
}

private fun Modifier.sheetDrag(drag: SheetDrag) = pointerInput(drag) {
    val tracker = VelocityTracker()
    var distance = 0f
    detectVerticalDragGestures(
        onDragStart = {
            tracker.resetTracking()
            distance = 0f
        },
        onDragEnd = { drag.finish(tracker.calculateVelocity().y) },
        onDragCancel = drag::cancel,
        onVerticalDrag = { change, amount ->
            // The sheet's local origin moves during a drag. Track cumulative travel.
            distance += amount
            tracker.addPosition(change.uptimeMillis, Offset(0f, distance))
            drag.move(amount)
        },
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun RenderSheet(
    sheetWidth: Dp,
    backdrop: GlassBackdrop?,
    background: Color?,
    dark: Boolean = LocalCrossSwiftDark.current,
    detentCount: Int,
    selectedDetentIndex: Int = -1,
    showsDragIndicator: Boolean = false,
    contentHeightDp: Double,
    onResize: (Float, Boolean) -> Unit,
    onSelectDetent: (Int) -> Unit = {},
    onDismiss: () -> Unit,
    content: @Composable (Dp) -> Unit,
) {
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val shape = RoundedCornerShape(36.dp)
    val surface = background ?: if (dark) Color(0xFF1C1C1E) else Color(0xFFF2F2F7)
    val containerColor = if (backdrop == null && surface.alpha > 0f) surface.copy(alpha = 1f) else surface
    val grabberColor = if (dark) Color(0x52FFFFFF) else Color(0x3D000000)

    val activeIdx = selectedDetentIndex
    val density = LocalDensity.current.density
    val resize by rememberUpdatedState(onResize)
    val select by rememberUpdatedState(onSelectDetent)
    val dismiss by rememberUpdatedState(onDismiss)
    val drag = remember(detentCount, activeIdx, density) {
        SheetDrag(activeIdx, detentCount, density, { value, ended -> resize(value, ended) }, { select(it) }, { dismiss() })
    }
    val resizable = detentCount > 1 && activeIdx >= 0
    val animatedHeight by animateDpAsState(
        targetValue = (contentHeightDp - (if (resizable) 0f else drag.delta)).coerceAtLeast(0.0).dp,
        animationSpec = if (resizable && drag.delta != 0f) snap() else spring(dampingRatio = 0.86f, stiffness = 310f),
        label = "ios27SheetDetentHeight",
    )

    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = sheetState,
        sheetMaxWidth = sheetWidth,
        sheetGesturesEnabled = !resizable,
        modifier = Modifier.padding(bottom = if (detentCount > 0) 8.dp else 0.dp),
        scrimColor = Color.Black.copy(alpha = 0.18f),
        shape = shape,
        containerColor = Color.Transparent,
        contentColor = if (dark) Color.White else Color.Black,
        dragHandle = null,
    ) {
        // The dialog owns its system bars while open, including live theme changes.
        val window = (LocalView.current.parent as? DialogWindowProvider)?.window
        LaunchedEffect(window, dark) {
            if (window != null) {
                WindowCompat.getInsetsController(window, window.decorView).apply {
                    isAppearanceLightStatusBars = !dark
                    isAppearanceLightNavigationBars = !dark
                }
            }
        }
        // The outer modifier is positioned before the modal's slide offset.
        // Keep sampling and clipping on the moving content, including the grabber.
        val glass = if (surface.alpha > 0f && (background == null || surface.alpha < 1f))
            controlMaterial(shape, dark, tint = background?.copy(alpha = 0.18f), source = LocalWindowSource.current) else null
        Column(
            modifier = Modifier.fillMaxWidth().clip(shape)
                .then(glass ?: Modifier.glassBackdrop(backdrop, 17.dp)
                    .background(containerColor)
                    .border(0.85.dp, SwiftUIPalette.specularRimBrush(dark), shape)),
        ) {
            if (showsDragIndicator) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(20.dp)
                        .sheetDrag(drag)
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = null,
                        ) {
                            if (detentCount > 1 && activeIdx >= 0) {
                                onSelectDetent((activeIdx + 1) % detentCount)
                            }
                        },
                    contentAlignment = Alignment.Center,
                ) {
                    Box(
                        modifier = Modifier
                            .size(width = 38.dp, height = 5.dp)
                            .clip(CircleShape)
                            .background(grabberColor),
                    )
                }
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(animatedHeight)
                    .then(if (resizable) Modifier.nestedScroll(drag).sheetDrag(drag) else Modifier),
                contentAlignment = Alignment.TopCenter,
            ) {
                content(animatedHeight)
            }
        }
    }
}

// MARK: - Search Bar (iOS 27 Search Field with Placement & Cancel)

@Composable
internal fun RenderSearchBar(
    dark: Boolean,
    text: String,
    placeholder: String?,
    placement: String = "automatic",
    isActive: Boolean = false,
    keyboardType: String? = null,
    autocapitalization: String? = null,
    enabled: Boolean,
    modifier: Modifier,
    onValueChange: (String) -> Unit,
    onActiveChange: ((Boolean) -> Unit)? = null,
    onSubmit: (() -> Unit)? = null,
) {
    val keyboardController = LocalSoftwareKeyboardController.current
    val resolvedKbType = resolveComposeKeyboardType(keyboardType, secure = false)
    val resolvedCap = resolveComposeCapitalization(autocapitalization, keyboardType, secure = false)
    val keyboardOptions = KeyboardOptions(
        capitalization = resolvedCap,
        keyboardType = resolvedKbType,
        imeAction = ImeAction.Search,
    )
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

    val isToolbar = placement == "toolbar"
    val isSidebar = placement == "sidebar"
    val fillBg = when {
        isToolbar -> if (dark) Color(0x2EFFFFFF) else Color(0x16767680)
        isSidebar -> if (dark) Color(0x22FFFFFF) else Color(0x12767680)
        placement.startsWith("navigationBarDrawer") -> if (dark) Color(0xCD252527) else Color(0xC4FAFAFC)
        else -> if (dark) SwiftUIPalette.FillTertiaryDark else SwiftUIPalette.FillTertiaryLight
    }
    val textColor = if (dark) Color.White else Color.Black
    val placeholderColor = if (dark) Color(0x88EBEBF5) else Color(0x783C3C43)
    val shape = if (isToolbar || placement.startsWith("navigationBarDrawer")) CircleShape else RoundedCornerShape(10.dp)

    Row(
        modifier = modifier.fillMaxSize(),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(
            modifier = Modifier
                .weight(1f)
                .fillMaxHeight()
                .then(
                    if (placement.startsWith("navigationBarDrawer")) {
                        LocalGlassSource.current?.navigationSurface(dark, shape)
                            ?: Modifier.liquidGlass(shape, dark, elevation = 5.dp, fillOverride = fillBg)
                    } else {
                        controlMaterial(shape, dark) ?: Modifier.clip(shape).background(fillBg)
                            .border(0.6.dp, SwiftUIPalette.specularRimBrush(dark), shape)
                    }
                )
                .padding(horizontal = if (isToolbar) 10.dp else 12.dp),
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
                        fontSize = if (isToolbar) 14.sp else 17.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                CrossSwiftTextInput(
                    text = text,
                    onValueChange = { next ->
                        if (next.isNotEmpty() && !isActive) {
                            onActiveChange?.invoke(true)
                        }
                        onValueChange(next)
                    },
                    enabled = enabled,
                    singleLine = true,
                    textStyle = TextStyle(fontSize = if (isToolbar) 14.sp else 17.sp, color = textColor),
                    cursorBrush = SolidColor(SwiftUIPalette.SystemBlue),
                    visualTransformation = VisualTransformation.None,
                    keyboardOptions = keyboardOptions,
                    keyboardActions = keyboardActions,
                    modifier = Modifier.fillMaxWidth(),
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
        if (isActive && enabled && onActiveChange != null && !isSidebar) {
            Text(
                text = "Cancel",
                color = SwiftUIPalette.SystemBlue,
                fontSize = 15.sp,
                fontWeight = FontWeight.Normal,
                modifier = Modifier
                    .clickable {
                        keyboardController?.hide()
                        onActiveChange(false)
                    }
                    .padding(horizontal = 4.dp),
            )
        }
    }
}

// MARK: - Confirmation dialog

@Composable
internal fun RenderConfirmationDialog(
    title: String,
    message: String,
    actions: List<AlertActionItem>,
    width: Dp,
    height: Dp,
    onAction: (Int) -> Unit,
    onDismiss: () -> Unit,
) {
    val dark = LocalCrossSwiftDark.current
    val fill = if (dark) SwiftUIPalette.AlertButtonDark else SwiftUIPalette.AlertButtonLight
    // The Swift presentation pass has already positioned the panel relative
    // to its attachment. Keep the popup anchored to this layout node.
    Box(Modifier.fillMaxSize()) {
        Popup(onDismissRequest = onDismiss, properties = PopupProperties(focusable = true)) {
            Column(
                modifier = Modifier
                    .size(width, height)
                    .liquidGlass(
                        window = true, shape = RoundedCornerShape(30.dp),
                        dark = dark,
                        elevation = 20.dp,
                        fillOverride = if (dark) SwiftUIPalette.AlertSurfaceDark else SwiftUIPalette.AlertSurfaceLight,
                    )
                    .padding(16.dp)
                    .verticalScroll(rememberScrollState()),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                if (title.isNotEmpty()) {
                    Text(title, color = if (dark) Color.White else Color.Black, fontSize = 17.sp,
                        textAlign = TextAlign.Center, fontWeight = FontWeight.Medium)
                }
                if (message.isNotEmpty()) {
                    Text(message, color = if (dark) Color.LightGray else Color.DarkGray, fontSize = 14.sp,
                        textAlign = TextAlign.Center)
                }
                actions.forEachIndexed { idx, action ->
                    IosAlertPillButton(action, fill, dark, Modifier.fillMaxWidth()) { onAction(idx) }
                }
            }
        }
    }
}

// MARK: - Popover (iOS 27 Glass Popover)

@Composable
internal fun RenderPopover(
    contentWidth: Dp,
    contentHeight: Dp,
    onDismiss: () -> Unit,
    content: @Composable () -> Unit,
) {
    val dark = LocalCrossSwiftDark.current
    // Anchor the popup to the child placed by RenderNodeList at the resolved
    // SwiftUI frame. Without a parent here Compose uses the whole window.
    Box(Modifier.fillMaxSize()) {
        Popup(
            onDismissRequest = onDismiss,
            properties = PopupProperties(focusable = true),
        ) {
            Box(
                modifier = Modifier
                    .size(width = contentWidth, height = contentHeight)
                    .liquidGlass(
                        window = true, shape = RoundedCornerShape(28.dp),
                        dark = dark,
                        elevation = 16.dp,
                        fillOverride = if (dark) SwiftUIPalette.AlertSurfaceDark else SwiftUIPalette.AlertSurfaceLight,
                    ),
            ) {
                content()
            }
        }
    }
}

// MARK: - DisclosureGroup Expandable Header (iOS 27 Rotating Right Chevron)

@Composable
internal fun RenderDisclosureHeader(
    expanded: Boolean,
    enabled: Boolean,
    modifier: Modifier,
    onToggle: () -> Unit,
    labelContent: @Composable () -> Unit,
) {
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
                .then(controlMaterial(CircleShape, dark, interactive = enabled) ?: Modifier)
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

// MARK: - DatePicker & TimePicker (iOS 27 Compact Chips + Modal Picker Dialogs)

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

private fun formatDateLabel(epochSeconds: Double): String {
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
internal fun RenderDatePicker(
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
    val accent = tint ?: SwiftUIPalette.SystemBlue

    var showDateDialog by remember { mutableStateOf(false) }
    var showTimeDialog by remember { mutableStateOf(false) }

    fun clampEpoch(candidate: Double): Double {
        var result = candidate
        if (minEpochSeconds != null && result < minEpochSeconds) result = minEpochSeconds
        if (maxEpochSeconds != null && result > maxEpochSeconds) result = maxEpochSeconds
        return result
    }

    val glass = LocalGlassRenderer.current != null
    val dark = LocalCrossSwiftDark.current
    val dateColors = DatePickerDefaults.colors(
        containerColor = if (glass) Color.Transparent else MaterialTheme.colorScheme.surfaceContainerHigh,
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
            shape = RoundedCornerShape(16.dp),
            color = if (glass) Color.Transparent else MaterialTheme.colorScheme.surfaceContainerLow,
            modifier = modifier.fillMaxSize().then(controlMaterial(RoundedCornerShape(16.dp), dark) ?: Modifier),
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

    val chipBg = if (dark) SwiftUIPalette.FillTertiaryDark else SwiftUIPalette.FillTertiaryLight
    val chipFg = if (dark) Color.White else Color.Black
    val chipShape = CircleShape
    val chipPadH = 9.dp
    val chipGap = 4.dp
    val chipTextStyle = MaterialTheme.typography.bodyLarge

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
                color = if (enabled && !glass) chipBg else Color.Transparent,
                contentColor = chipFg,
                modifier = Modifier
                    .clip(chipShape)
                    .then(if (enabled) controlMaterial(chipShape, dark, interactive = true) ?: Modifier else Modifier)
                    .clickable(enabled = enabled) { showDateDialog = true },
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = chipPadH, vertical = 5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(
                        text = formatDateLabel(safeEpoch),
                        style = chipTextStyle,
                        color = chipFg,
                        maxLines = 1,
                        softWrap = false,
                    )
                }
            }
        }

        if (showsTime) {
            Surface(
                shape = chipShape,
                color = if (enabled && !glass) chipBg else Color.Transparent,
                contentColor = chipFg,
                modifier = Modifier
                    .clip(chipShape)
                    .then(if (enabled) controlMaterial(chipShape, dark, interactive = true) ?: Modifier else Modifier)
                    .clickable(enabled = enabled) { showTimeDialog = true },
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = chipPadH, vertical = 5.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(
                        text = formatTimeLabel(safeEpoch),
                        style = chipTextStyle,
                        color = chipFg,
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
            modifier = controlMaterial(RoundedCornerShape(28.dp), dark, source = LocalWindowSource.current) ?: Modifier,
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
            containerColor = if (glass) Color.Transparent else MaterialTheme.colorScheme.surfaceContainerHigh,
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
                modifier = controlMaterial(RoundedCornerShape(28.dp), dark, source = LocalWindowSource.current) ?: Modifier,
                shape = RoundedCornerShape(28.dp),
                color = if (glass) Color.Transparent else MaterialTheme.colorScheme.surfaceContainerHigh,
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

// MARK: - Additional Crisp Vector Glyphs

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
