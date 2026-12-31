package dev.crossswift.swiftui

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.ActivityInfo
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.graphics.SurfaceTexture
import android.view.Choreographer
import android.view.Surface
import android.view.TextureView
import androidx.annotation.Keep
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitLongPressOrCancellation
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.tween
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.core.spring
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredHeight
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.GenericShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.IndicationNodeFactory
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.interaction.FocusInteraction
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.LocalRippleConfiguration
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.node.DelegatableNode
import androidx.compose.ui.node.DrawModifierNode
import androidx.compose.ui.node.invalidateDraw
import kotlinx.coroutines.launch
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Fill
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.withContext
import java.nio.ByteBuffer
import java.util.concurrent.atomic.AtomicBoolean
import org.json.JSONArray
import org.json.JSONObject
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/// The colour scheme this control resolved inside the SwiftUI tree. Native
/// chrome follows it instead of the device setting, so a forced-dark editor
/// keeps dark switches and sliders on a light device.
internal val LocalCrossSwiftDark = staticCompositionLocalOf { false }
private val glassControls = setOf(
    "button", "semanticButton", "menu", "stepper", "progressLinear", "progressCircular", "checkbox",
    "wheelPicker", "datePicker", "timePicker", "textField", "searchField", "disclosureHeader",
)

private val LocalParentOpacity = staticCompositionLocalOf { 1f }

// The Swift snapshot includes ancestor opacity. Compose already composites the parent.
@Composable
private fun relativeOpacity(opacity: Float): Float {
    val parent = LocalParentOpacity.current
    return if (parent > 0f) (opacity / parent).coerceIn(0f, 1f) else 0f
}

// Composed hit areas and list rows use a uniform highlight. Controls with
// custom press animations opt out of indications at their clickable modifier.
private data class SwiftUIPressIndication(val highlight: Boolean) : IndicationNodeFactory {
    override fun create(interactionSource: InteractionSource): DelegatableNode =
        PressNode(interactionSource, highlight)

    private class PressNode(val source: InteractionSource, val highlight: Boolean) : Modifier.Node(), DrawModifierNode {
        private var pressed = false
        private var focused = false

        override fun onAttach() {
            coroutineScope.launch {
                val active = mutableSetOf<PressInteraction.Press>()
                source.interactions.collect { event ->
                    when (event) {
                        is PressInteraction.Press -> active.add(event)
                        is PressInteraction.Release -> active.remove(event.press)
                        is PressInteraction.Cancel -> active.remove(event.press)
                        is FocusInteraction.Focus -> focused = true
                        is FocusInteraction.Unfocus -> focused = false
                        else -> return@collect
                    }
                    pressed = active.isNotEmpty()
                    invalidateDraw()
                }
            }
        }

        override fun onDetach() {
            pressed = false
            focused = false
        }

        override fun ContentDrawScope.draw() {
            drawContent()
            val radius = CornerRadius(if (size.height <= 44.dp.roundToPx()) size.minDimension / 2 else 10.dp.toPx())
            if (highlight && pressed) drawRoundRect(Color(0x28787880), cornerRadius = radius)
            if (focused) drawRoundRect(Color(0xFF007AFF), cornerRadius = radius, style = Stroke(2.dp.toPx()))
        }
    }
}

// The large title and the inline title follow the same destination's scroll state.
private val LocalNavigationScroll = staticCompositionLocalOf<ScrollState?> { null }

@Composable
private fun isNavigationTitleCollapsed(scroll: ScrollState?, height: Int, density: Float): Boolean {
    val threshold = height * density * 0.75f
    val collapsed by remember(scroll, threshold) {
        derivedStateOf { scroll != null && scroll.value >= threshold }
    }
    return collapsed
}

// ScrollState stops at zero. Consume just the remaining downward drag so that
// the pinned drawer and the scrolling title share one resisted translation.
private class DrawerPull(private val scroll: ScrollState, private val limit: Float) : NestedScrollConnection {
    private var drag by mutableFloatStateOf(0f)
    val displacement: Float get() = limit * drag / (2f * limit + drag)

    override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
        if (source != NestedScrollSource.UserInput || available.y <= 0f || scroll.value != 0) return Offset.Zero
        drag += available.y
        return Offset(0f, available.y)
    }

    override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
        if (drag <= 0f || available.y >= 0f) return Offset.Zero
        val delta = max(-drag, available.y)
        drag += delta
        return Offset(0f, delta)
    }

    override suspend fun onPreFling(available: Velocity): Velocity =
        if (drag > 0f) Velocity(0f, available.y) else Velocity.Zero

    suspend fun release() {
        if (drag > 0f) animate(drag, 0f, animationSpec = spring(stiffness = 400f)) { value, _ ->
            drag = value.coerceAtLeast(0f)
        }
    }
}

// Record the page once. Only the narrow strips behind the bars need a blur.
// The gradient also keeps controls legible when hardware blur is unavailable.
private fun Modifier.scrollEdgeEffect(
    top: Dp, drawer: Dp, bottom: Dp, title: Dp, scroll: ScrollState, surface: Color,
): Modifier = drawWithCache {
    val page = obtainGraphicsLayer()
    val radius = 9.dp.toPx()
    val feather = 32.dp.toPx()
    val topExtent = if (top > 0.dp) top.toPx() + 18.dp.toPx() else 0f
    val bottomExtent = if (bottom > 0.dp) bottom.toPx() + 6.dp.toPx() else 0f
    val blur = BlurEffect(radius, radius, TileMode.Clamp)
    val topLayer = obtainGraphicsLayer().apply { renderEffect = blur }
    val bottomLayer = obtainGraphicsLayer().apply { renderEffect = blur }
    onDrawWithContent {
        val offset = scroll.value.toFloat()
        val behindTop = topExtent > 0f && offset > 0f
        val behindBottom = bottomExtent > 0f && scroll.canScrollForward
        if (!behindTop && !behindBottom) {
            drawContent()
            return@onDrawWithContent
        }
        page.record { this@onDrawWithContent.drawContent() }
        drawLayer(page)
        fun drawEdge(atTop: Boolean, extent: Float, strength: Float) {
            val strip = extent.coerceIn(1f, max(1f, size.height / 2))
            val y = if (atTop) 0f else size.height - strip
            val layer = if (atTop) topLayer else bottomLayer
            val fade = min(if (atTop) 22.dp.toPx() else feather, strip)
            if (blur.isSupported()) {
                // Fade the actual blurred pixels as well as the tint. A rectangular
                // blur alone produces a hard cut through text near the scroll edge.
                layer.record(size = IntSize(size.width.roundToInt(), strip.roundToInt().coerceAtLeast(1))) {
                    drawRect(surface)
                    translate(top = -y) { drawLayer(page) }
                    val mask = if (atTop) {
                        Brush.verticalGradient(listOf(Color.Black, Color.Transparent), startY = size.height - fade)
                    } else {
                        Brush.verticalGradient(listOf(Color.Transparent, Color.Black), endY = fade)
                    }
                    drawRect(mask, blendMode = BlendMode.DstIn)
                }
                layer.alpha = strength
                translate(top = y) { drawLayer(layer) }
            }
            val stops = if (atTop) {
                arrayOf(0f to surface, 0.70f to surface.copy(alpha = if (blur.isSupported()) 0.54f else 0.84f), 1f to Color.Transparent)
            } else {
                arrayOf(0f to Color.Transparent, 0.58f to surface.copy(alpha = if (blur.isSupported()) 0.48f else 0.72f), 1f to surface)
            }
            clipRect(top = y, bottom = y + strip) {
                drawRect(Brush.verticalGradient(*stops, startY = y, endY = y + strip), alpha = strength)
            }
        }
        if (behindTop) {
            val pinned = ((offset - title.toPx()) / feather).coerceIn(0f, 1f)
            drawEdge(true, topExtent - drawer.toPx() * (1f - pinned), (offset / feather).coerceAtMost(1f))
        }
        if (behindBottom) {
            drawEdge(false, bottomExtent, ((scroll.maxValue - offset) / feather).coerceIn(0f, 1f))
        }
    }
}

/// Node path prefix for images whose bytes live in SwiftUI's ImageFrameStore.
private const val MEM_IMAGE_PREFIX = "mem://"

/** Presents one Swift renderer inside a bounded Compose layout with faithful iOS 1:1 UI/UX. */
@Keep
class SwiftUIComposeHost(
    private var handle: Long,
    private val onOpenURL: ((String) -> Unit)? = null,
) : AutoCloseable {
    // Installed by the generated activity only when the optional renderer is linked.
    internal var glassRenderer: (@Composable () -> GlassRenderer?)? = null

    private var controls by mutableStateOf(emptyList<Control>())
    private val nodeCache = HashMap<String, Control>()
    private val childOrderCache = ControlChildOrders()
    private val assembledCache = HashMap<String, Control>()
    private var rootOrder: List<String> = emptyList()
    private var sessionGeneration: Long = -1L
    private var isRequestingFullSync: Boolean = false
    var rootBackground by mutableStateOf<Color?>(null)
        private set
    var themeAccent by mutableStateOf<Color?>(null)
        private set
    var themeDark by mutableStateOf<Boolean?>(null)
        private set

    fun resolveMaterialColorScheme(systemDark: Boolean): ColorScheme =
        buildCrossSwiftMaterialColorScheme(
            dark = themeDark ?: systemDark,
            accent = themeAccent,
            surface = rootBackground,
        )
    private var areSystemBarsHidden by mutableStateOf(false)
    private val activeNativeSurfaces = HashMap<Int, NativeSurfaceHolder>()
    private var safeTopInsetDp by mutableStateOf(0.dp)
    private var safeLeftInsetDp by mutableStateOf(0.dp)
    private var safeBottomInsetDp by mutableStateOf(0.dp)
    private var safeRightInsetDp by mutableStateOf(0.dp)
    private var viewportWidthDp by mutableStateOf(0.0)
    private var viewportHeightDp by mutableStateOf(0.0)
    private var textMetrics: TextMetrics? = null
    private var hostContext: Context? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private val asyncRenderPending = AtomicBoolean(false)
    private var animationFrameScheduled = false
    private val animationFrameCallback = Choreographer.FrameCallback {
        animationFrameScheduled = false
        if (handle != 0L && textMetrics != null) {
            update(nativeTickAnimation(handle))
        }
    }

    init {
        requireMainThread()
        require(handle != 0L) { "Missing Swift renderer" }
    }

    /** Called from Swift (potentially off the UI thread) when async state/task/observable writes occur. */
    @Keep
    fun scheduleAsyncRender() {
        if (!asyncRenderPending.compareAndSet(false, true)) return
        mainHandler.post {
            asyncRenderPending.set(false)
            if (handle != 0L && textMetrics != null) {
                update(nativeFlushRender(handle))
            }
        }
    }

    /** Called from Swift's OpenURLAction environment hook. */
    @Keep
    fun openURL(url: String) {
        if (url.isEmpty()) return
        mainHandler.post {
            val custom = onOpenURL
            if (custom != null) {
                custom(url)
                return@post
            }
            val ctx = hostContext ?: return@post
            try {
                val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                ctx.startActivity(intent)
            } catch (_: Throwable) {
            }
        }
    }

    /** Called from Swift to lock or unlock Android Activity screen orientation (`0` = all, `1` = portrait, `2` = landscape). */
    @Keep
    fun setOrientation(mode: Int) {
        mainHandler.post {
            val activity = hostContext as? Activity ?: return@post
            activity.requestedOrientation = when (mode) {
                1 -> ActivityInfo.SCREEN_ORIENTATION_USER_PORTRAIT
                2 -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                else -> ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            }
        }
    }

    /** Called from Swift `.statusBarHidden(...)` to hide or show system bars in immersive mode. */
    @Keep
    fun setSystemBarsHidden(hidden: Boolean) {
        mainHandler.post {
            areSystemBarsHidden = hidden
            val activity = hostContext as? Activity ?: return@post
            val window = activity.window ?: return@post
            val controller = WindowCompat.getInsetsController(window, window.decorView)
            controller.systemBarsBehavior =
                WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            if (hidden) {
                controller.hide(WindowInsetsCompat.Type.systemBars())
            } else {
                controller.show(WindowInsetsCompat.Type.systemBars())
            }
        }
    }

    /** Called from Swift (`@FocusState = false`, `UIResponder.resignFirstResponder`, or scroll dismissal) to hide the IME. */
    @Keep
    fun hideSoftKeyboard() {
        mainHandler.post {
            val activity = hostContext as? Activity ?: return@post
            val window = activity.window ?: return@post
            val decorView = window.decorView
            decorView.findFocus()?.clearFocus()
            WindowCompat.getInsetsController(window, decorView)
                .hide(WindowInsetsCompat.Type.ime())
        }
    }

    private inner class NativeSurfaceHolder(val token: Int) {
        var surface: Surface? = null
        var active: Boolean = true
        var frameScheduled: Boolean = false

        val frameCallback: Choreographer.FrameCallback = Choreographer.FrameCallback {
            frameScheduled = false
            if (!active || surface == null || handle == 0L) return@FrameCallback
            val nextDelayMs = nativeSurfaceFrame(handle, token)
            scheduleNext(nextDelayMs)
        }

        val delayedPostRunnable: Runnable = Runnable {
            if (!active || surface == null || handle == 0L) {
                frameScheduled = false
                return@Runnable
            }
            Choreographer.getInstance().postFrameCallback(frameCallback)
        }

        fun scheduleNext(delayMs: Int) {
            if (!active || surface == null || handle == 0L || delayMs < 0) return
            if (frameScheduled) return
            frameScheduled = true
            if (delayMs == 0) {
                Choreographer.getInstance().postFrameCallback(frameCallback)
            } else {
                mainHandler.postDelayed(delayedPostRunnable, delayMs.toLong())
            }
        }

        fun kickImmediate() {
            cancelPending()
            if (!active || surface == null || handle == 0L) return
            val nextDelayMs = nativeSurfaceFrame(handle, token)
            scheduleNext(nextDelayMs)
        }

        fun cancelPending() {
            if (frameScheduled) {
                frameScheduled = false
                Choreographer.getInstance().removeFrameCallback(frameCallback)
                mainHandler.removeCallbacks(delayedPostRunnable)
            }
        }

        fun destroySurface() {
            cancelPending()
            val s = surface ?: return
            surface = null
            if (handle != 0L) {
                nativeSurfaceDestroyed(handle, token)
            }
            s.release()
        }
    }

    private fun scheduleAnimationFrameIfNeeded(hasActiveAnimations: Boolean) {
        if (hasActiveAnimations && !animationFrameScheduled && handle != 0L) {
            animationFrameScheduled = true
            Choreographer.getInstance().postFrameCallback(animationFrameCallback)
        }
    }

    private data class EdgeBleed(
        val top: Double = 0.0,
        val left: Double = 0.0,
        val bottom: Double = 0.0,
        val right: Double = 0.0,
        val drawer: Double = 0.0,
    ) {
        val isNonZero: Boolean get() = top > 0.0 || left > 0.0 || bottom > 0.0 || right > 0.0
    }

    private fun computeEdgeBleed(
        frame: Control,
        screenOriginX: Double,
        screenOriginY: Double,
        allowSafeAreaBleed: Boolean,
    ): EdgeBleed {
        if (!allowSafeAreaBleed) return EdgeBleed()
        val topInset = safeTopInsetDp.value.toDouble()
        val leftInset = safeLeftInsetDp.value.toDouble()
        val bottomInset = safeBottomInsetDp.value.toDouble()
        val rightInset = safeRightInsetDp.value.toDouble()
        if (topInset <= 0.5 && leftInset <= 0.5 && bottomInset <= 0.5 && rightInset <= 0.5) {
            return EdgeBleed()
        }
        val vpW = viewportWidthDp
        val vpH = viewportHeightDp
        val sx = screenOriginX + frame.x
        val sy = screenOriginY + frame.y
        val sMaxX = sx + frame.width
        val sMaxY = sy + frame.height
        val eps = 2.5

        val atTop = topInset > 0.5 && kotlin.math.abs(sy - topInset) <= eps
        val atLeft = leftInset > 0.5 && kotlin.math.abs(sx - leftInset) <= eps
        val atBottom = bottomInset > 0.5 && vpH > 0.0 && kotlin.math.abs(sMaxY - (vpH - bottomInset)) <= eps
        val atRight = rightInset > 0.5 && vpW > 0.0 && kotlin.math.abs(sMaxX - (vpW - rightInset)) <= eps

        return when (frame.kind) {
            "navBar" -> EdgeBleed(
                top = if (atTop) topInset else 0.0,
                left = if (atLeft) leftInset else 0.0,
                right = if (atRight) rightInset else 0.0,
            )
            "tabBar", "bottomBar" -> EdgeBleed(
                left = if (atLeft) leftInset else 0.0,
                bottom = if (atBottom) bottomInset else 0.0,
                right = if (atRight) rightInset else 0.0,
            )
            "navStack" -> EdgeBleed(
                top = if (atTop) topInset else 0.0,
                left = if (atLeft) leftInset else 0.0,
                bottom = if (atBottom) bottomInset else 0.0,
                right = if (atRight) rightInset else 0.0,
            )
            "scroll" -> EdgeBleed(
                top = if (frame.scrollVertical && atTop) topInset else 0.0,
                left = if (frame.scrollHorizontal && atLeft) leftInset else 0.0,
                bottom = if (frame.scrollVertical && atBottom) bottomInset else 0.0,
                right = if (frame.scrollHorizontal && atRight) rightInset else 0.0,
            )
            "tabContent", "clip" -> if (frame.cornerRadius == 0.0) {
                EdgeBleed(
                    top = if (atTop) topInset else 0.0,
                    left = if (atLeft) leftInset else 0.0,
                    bottom = if (atBottom) bottomInset else 0.0,
                    right = if (atRight) rightInset else 0.0,
                )
            } else {
                EdgeBleed()
            }
            else -> EdgeBleed()
        }
    }

    @OptIn(ExperimentalMaterial3Api::class)
    @Composable
    fun Content(modifier: Modifier = Modifier, bottomSystemBarInset: Dp = 0.dp) {
        hostContext = LocalContext.current
        var viewport by remember(this) { mutableStateOf(IntSize.Zero) }
        val measurer = rememberTextMeasurer()
        val density = LocalDensity.current
        val layoutDirection = LocalLayoutDirection.current
        val dark = isSystemInDarkTheme()
        val metrics = remember(measurer, density) { TextMetrics(measurer, density) }

        val systemSafeArea = WindowInsets.systemBars.union(WindowInsets.displayCutout)
        val rawTopDp = with(density) { systemSafeArea.getTop(density).toDp().value.toDouble() }
        val rawLeftDp = with(density) { systemSafeArea.getLeft(density, layoutDirection).toDp().value.toDouble() }
        val rawBottomDp = with(density) {
            max(systemSafeArea.getBottom(density).toDp().value.toDouble(), bottomSystemBarInset.value.toDouble())
        }
        val rawRightDp = with(density) { systemSafeArea.getRight(density, layoutDirection).toDp().value.toDouble() }
        val isLandscapeViewport = viewport.width > viewport.height
        var cachedSafeInsets by remember(this, isLandscapeViewport) {
            mutableStateOf(doubleArrayOf(rawTopDp, rawLeftDp, rawBottomDp, rawRightDp))
        }
        val anyNonZero = rawTopDp > 0.0 || rawLeftDp > 0.0 || rawBottomDp > 0.0 || rawRightDp > 0.0
        if (!areSystemBarsHidden || anyNonZero) {
            if (cachedSafeInsets[0] != rawTopDp ||
                cachedSafeInsets[1] != rawLeftDp ||
                cachedSafeInsets[2] != rawBottomDp ||
                cachedSafeInsets[3] != rawRightDp
            ) {
                cachedSafeInsets = doubleArrayOf(rawTopDp, rawLeftDp, rawBottomDp, rawRightDp)
            }
        }
        safeTopInsetDp = if (areSystemBarsHidden) 0.dp else cachedSafeInsets[0].dp
        safeLeftInsetDp = if (areSystemBarsHidden) 0.dp else cachedSafeInsets[1].dp
        safeBottomInsetDp = if (areSystemBarsHidden) 0.dp else cachedSafeInsets[2].dp
        safeRightInsetDp = if (areSystemBarsHidden) 0.dp else cachedSafeInsets[3].dp
        if (viewport.width > 0 && viewport.height > 0) {
            viewportWidthDp = viewport.width / density.density.toDouble()
            viewportHeightDp = viewport.height / density.density.toDouble()
        }

        // Mount after Compose has measured the viewport, outside its measure/layout pass.
        LaunchedEffect(this, viewport, metrics) {
            if (handle != 0L && viewport.width > 0 && viewport.height > 0) {
                val invalidateMeasurements = textMetrics != metrics
                textMetrics = metrics
                update(nativeSetColorScheme(handle, dark))
                update(
                    nativeSetSafeAreaInsets(
                        handle,
                        cachedSafeInsets[0],
                        cachedSafeInsets[1],
                        cachedSafeInsets[2],
                        cachedSafeInsets[3],
                    )
                )
                update(
                    nativeResize(
                        handle,
                        viewport.width / density.density.toDouble(),
                        viewport.height / density.density.toDouble(),
                        invalidateMeasurements,
                    )
                )
            }
        }

        LaunchedEffect(this, cachedSafeInsets, metrics) {
            if (handle != 0L && textMetrics != null && viewport.width > 0 && viewport.height > 0) {
                update(
                    nativeSetSafeAreaInsets(
                        handle,
                        cachedSafeInsets[0],
                        cachedSafeInsets[1],
                        cachedSafeInsets[2],
                        cachedSafeInsets[3],
                    )
                )
            }
        }

        // Keep SwiftUI's EnvironmentValues.colorScheme in sync with Android dark mode changes.
        LaunchedEffect(this, dark, metrics) {
            if (handle != 0L && textMetrics != null && viewport.width > 0 && viewport.height > 0) {
                update(nativeSetColorScheme(handle, dark))
            }
        }

        // Report IME height transitions to Swift so UIKeyboardWillShow/WillHide notifications fire.
        val imeBottomDp = with(density) { WindowInsets.ime.getBottom(density).toDp().value.toDouble() }
        LaunchedEffect(this, imeBottomDp, viewport, metrics) {
            if (handle != 0L && textMetrics != null && viewport.width > 0 && viewport.height > 0) {
                update(
                    nativeKeyboardHeightChanged(
                        handle,
                        imeBottomDp,
                        viewport.width / density.density.toDouble(),
                        viewport.height / density.density.toDouble(),
                    )
                )
            }
        }

        val snapshot = controls
        val effectiveDark = themeDark ?: dark
        val renderer = glassRenderer?.invoke()
        val windowSource = renderer?.rememberPage()
        Box(modifier = modifier.fillMaxSize().clipToBounds().onSizeChanged { viewport = it }
            .then(renderer?.input ?: Modifier).then(windowSource?.source ?: Modifier)) {
            CompositionLocalProvider(
                LocalCrossSwiftDark provides effectiveDark,
                LocalGlassRenderer provides renderer,
                LocalWindowSource provides windowSource,
                LocalIndication provides SwiftUIPressIndication(highlight = true),
                LocalRippleConfiguration provides null,
            ) {
                RenderNodeList(
                    nodes = snapshot,
                    metrics = metrics,
                    modifier = Modifier.fillMaxSize(),
                    screenOriginX = 0.0,
                    screenOriginY = 0.0,
                    allowSafeAreaBleed = true,
                )
            }
        }
    }

    @Composable
    private fun RenderNodeList(
        nodes: List<Control>,
        metrics: TextMetrics,
        modifier: Modifier = Modifier,
        screenOriginX: Double = 0.0,
        screenOriginY: Double = 0.0,
        childOffsetX: Double = 0.0,
        childOffsetY: Double = 0.0,
        allowSafeAreaBleed: Boolean = false,
        containerHeight: Double = 0.0,
        bottomOverlap: Double = 0.0,
    ) {
        val density = metrics.density
        // Swift measures the unobstructed viewport. Extend only the primary scroll
        // surface under the bars and reinsert those insets inside its scroll range.
        // Sheets and clipped containers still own tab bars. Only the system inset
        // depends on whether this layout can extend into the system bars.
        val tabBar = nodes.firstOrNull { it.kind == "tabBar" }
        val navBar = if (containerHeight > 0) nodes.firstOrNull { it.kind == "navBar" } else null
        val drawer = if (navBar == null) null else nodes.firstOrNull {
            it.kind == "searchField" && it.styleName == "navigationBarDrawer.always"
        }
        val pageScroll = if (drawer != null) LocalNavigationScroll.current else null
        val pull = if (pageScroll != null && navBar?.styleName == "collapsible") {
            val connection = remember(pageScroll, density) { DrawerPull(pageScroll, 180f * density.density) }
            val scrolling = pageScroll.isScrollInProgress
            LaunchedEffect(connection, scrolling) {
                if (!scrolling) connection.release()
            }
            connection
        } else null
        val bleeds = nodes.map { frame ->
            val safe = computeEdgeBleed(
                frame = frame,
                screenOriginX = screenOriginX + childOffsetX,
                screenOriginY = screenOriginY + childOffsetY,
                allowSafeAreaBleed = allowSafeAreaBleed,
            )
            val bottom = frame.y + frame.height
            val reachesBottom = containerHeight > 0 && kotlin.math.abs(bottom - containerHeight) < 2.5
            when {
                frame.kind == "tabContent" && tabBar != null && bottom <= tabBar.y + 1 -> {
                    val barBottom = tabBar.y + tabBar.height
                    val inset = if (allowSafeAreaBleed && kotlin.math.abs(screenOriginY + childOffsetY + barBottom -
                        (viewportHeightDp - safeBottomInsetDp.value)) <= 2.5) safeBottomInsetDp.value else 0f
                    safe.copy(bottom = barBottom - bottom + inset)
                }
                frame.kind == "navStack" && reachesBottom -> safe.copy(bottom = max(safe.bottom, bottomOverlap))
                frame.kind == "scroll" && frame.scrollVertical -> {
                    val gap = if (navBar != null) frame.y - navBar.y - navBar.height else 0.0
                    val belowDrawer = navBar != null && drawer != null && gap > 0 && drawer.y >= navBar.y + navBar.height - 1 &&
                        drawer.y + drawer.height <= frame.y + 1
                    val belowBar = navBar != null && (kotlin.math.abs(gap) < 2.5 || belowDrawer)
                    safe.copy(
                        top = if (belowBar) frame.y + childOffsetY else safe.top,
                        bottom = if (reachesBottom) max(safe.bottom, bottomOverlap) else safe.bottom,
                        drawer = if (belowDrawer) gap else 0.0,
                    )
                }
                else -> safe
            }
        }
        // The sheet lives in a separate window and is absent from the host display list.
        val sheetSource = rememberBackdrop(nodes.any { node ->
            val alpha = node.background?.alpha ?: 1f
            node.kind == "sheet" && node.styleName != "fullScreenCover" && alpha > 0f && alpha < 1f
        }, crossWindow = true)
        val sourceNode = when {
            tabBar != null -> nodes.firstOrNull { it.kind == "tabContent" }
            navBar != null -> nodes.firstOrNull { it.kind == "scroll" && it.scrollVertical }
            else -> null
        }
        // A single page capture serves its sibling bars, never the source itself.
        val renderer = LocalGlassRenderer.current
        val glass = if (sourceNode != null || navBar != null) renderer?.rememberPage() else null
        // Only earlier, overlapping siblings can supply a backdrop. A captured
        // ancestor would recursively sample its own glass. Share each source.
        val plates = if (renderer == null) emptyMap() else remember(nodes) { glassSources(nodes) }
        val inline = if (plates.isEmpty()) emptyMap() else plates.values.distinct().associateWith { index ->
            key(nodes[index].key) { renderer?.rememberPage() }
        }
        val groups = if (renderer == null) emptyMap() else nodes.mapNotNull { it.glass }
            .filter { it.container != null }.groupBy { it.container }
        val pageSource = rememberBackdrop(sourceNode != null && glass == null)
        Layout(
            modifier = modifier.recordBackdrop(sheetSource),
            content = {
                nodes.forEachIndexed { index, control ->
                    val bleed = bleeds[index]
                    val childScreenX = screenOriginX + childOffsetX + control.x - bleed.left
                    val childScreenY = screenOriginY + childOffsetY + control.y - bleed.top
                    val region = control.glass
                    val group = region?.container?.let { groups[it] }
                    val first = group?.firstOrNull() === region && group != null
                    val overlay = control === tabBar || control === navBar || control.kind == "searchField" ||
                        control.kind == "bottomBar" || control.kind == "keyboardToolbar"
                    val source = when {
                        overlay && glass != null -> glass
                        index in plates -> inline[plates.getValue(index)]
                        else -> LocalGlassSource.current
                    }
                    key(when {
                        first -> "glassGroup/" + region.container
                        region != null && group == null -> "glass/" + region.key
                        else -> control.key
                    }) {
                        if (renderer != null && region != null) {
                            if (first || group == null) {
                                renderer.Effects(group ?: listOf(region), source, control.dark ?: LocalCrossSwiftDark.current,
                                    Modifier.fillMaxSize().alpha(relativeOpacity(control.opacity)))
                            } else Box(Modifier.fillMaxSize())
                        } else RenderControl(
                            control = control,
                            metrics = metrics,
                            capture = if (control === sourceNode) {
                                (glass?.source ?: Modifier).recordBackdrop(pageSource)
                            } else inline[index]?.source ?: Modifier,
                            pageGlass = source,
                            backdrop = when {
                                control.kind == "sheet" -> sheetSource
                                control === tabBar || control === navBar || control === drawer -> pageSource
                                else -> LocalGlassBackdrop.current
                            },
                            bleed = bleed,
                            drawerPull = if (bleed.drawer > 0) pull else null,
                            screenOriginX = childScreenX,
                            screenOriginY = childScreenY,
                            allowSafeAreaBleed = allowSafeAreaBleed,
                        )
                    }
                }
            },
        ) { children, constraints ->
            val scale = density.density
            val placeables = children.mapIndexed { index, child ->
                val frame = nodes[index]
                val bleed = bleeds[index]
                var width = ((frame.width + bleed.left + bleed.right) * scale).roundToInt().coerceAtLeast(0)
                val height = ((frame.height + bleed.top + bleed.bottom) * scale).roundToInt().coerceAtLeast(0)
                // Material 3 graphical DatePicker needs ~320dp+ to display all 7 weekday columns cleanly.
                if (frame.kind == "datePicker" && frame.styleName == "graphical" && constraints.hasBoundedWidth) {
                    val avail = (constraints.maxWidth - ((frame.x + childOffsetX - bleed.left) * scale).roundToInt()).coerceAtLeast(width)
                    width = minOf(avail, maxOf(width, (344 * scale).roundToInt()))
                }
                child.measure(Constraints.fitPrioritizingWidth(width, width, height, height))
            }
            val layoutW = if (constraints.hasBoundedWidth) constraints.maxWidth else constraints.minWidth
            val layoutH = if (constraints.hasBoundedHeight) constraints.maxHeight else constraints.minHeight
            layout(layoutW, layoutH) {
                placeables.forEachIndexed { index, child ->
                    val frame = nodes[index]
                    val bleed = bleeds[index]
                    val drawerOffset = if (frame === drawer && navBar?.styleName == "collapsible") {
                        ((navBar.intValue * scale).roundToInt() - (pageScroll?.value ?: 0)).coerceAtLeast(0)
                    } else 0
                    child.place(
                        ((frame.x + childOffsetX - bleed.left) * scale).roundToInt(),
                        ((frame.y + childOffsetY - bleed.top) * scale).roundToInt() + drawerOffset +
                            (if (frame === drawer) pull?.displacement?.roundToInt() ?: 0 else 0),
                        zIndex = if (frame === navBar || frame === drawer) 1f else 0f,
                    )
                }
            }
        }
    }

    /// Decodes a JPEG/PNG frame at no more than the pixels the composable
    /// draws. On API 28+ ImageDecoder sets a bounded target size and keeps the
    /// immutable UI bitmap in graphics memory; older releases sample with
    /// BitmapFactory. A decode failure leaves the previous frame visible.
    private fun decodeMemoryFrame(bytes: ByteArray, targetWidth: Int, targetHeight: Int): ImageBitmap? {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            return try {
                val source = ImageDecoder.createSource(ByteBuffer.wrap(bytes))
                ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                    decoder.allocator = ImageDecoder.ALLOCATOR_HARDWARE
                    if (targetWidth > 0 && targetHeight > 0) {
                        val scale = min(
                            min(targetWidth.toFloat() / info.size.width, targetHeight.toFloat() / info.size.height),
                            1f,
                        )
                        if (scale < 1f) {
                            decoder.setTargetSize(
                                (info.size.width * scale).roundToInt().coerceAtLeast(1),
                                (info.size.height * scale).roundToInt().coerceAtLeast(1),
                            )
                        }
                    }
                }.asImageBitmap()
            } catch (_: Throwable) {
                null
            }
        }
        val options = BitmapFactory.Options()
        if (targetWidth > 0 && targetHeight > 0) {
            options.inJustDecodeBounds = true
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
            if (options.outWidth > 0 && options.outHeight > 0) {
                val factor = max(
                    options.outWidth.toFloat() / targetWidth,
                    options.outHeight.toFloat() / targetHeight,
                )
                if (factor >= 2f) {
                    var sample = 1
                    while (sample * 2 <= factor) sample *= 2
                    options.inSampleSize = sample
                }
            }
            options.inJustDecodeBounds = false
        }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)?.asImageBitmap()
    }

    /// Decodes a frame-backed image off the main thread. Frames that arrive
    /// while the decoder is busy are conflated to the newest one, so a slow
    /// decode drops stale viewfinder frames instead of queueing a backlog.
    @Composable
    private fun rememberMemoryImage(path: String, targetWidth: Int, targetHeight: Int): ImageBitmap? {
        val channel = remember { Channel<ByteArray>(Channel.CONFLATED) }
        var frame by remember { mutableStateOf<ImageBitmap?>(null) }
        val target = rememberUpdatedState(targetWidth to targetHeight)
        DisposableEffect(channel) {
            onDispose { channel.close() }
        }
        LaunchedEffect(channel) {
            for (bytes in channel) {
                val (width, height) = target.value
                val decoded = withContext(Dispatchers.Default) {
                    decodeMemoryFrame(bytes, width, height)
                }
                if (decoded != null) frame = decoded
            }
        }
        LaunchedEffect(path) {
            // The JNI byte-array copy is proportional to the frame size; run
            // it on the decode pool too so the UI thread only posts the path.
            val bytes = withContext(Dispatchers.Default) {
                if (handle != 0L) nativeImageBytes(handle, path) else null
            }
            if (bytes != null) channel.trySend(bytes)
        }
        return frame
    }

    @Composable
    private fun RenderControl(
        control: Control,
        metrics: TextMetrics,
        capture: Modifier,
        pageGlass: GlassPage?,
        backdrop: GlassBackdrop?,
        bleed: EdgeBleed = EdgeBleed(),
        drawerPull: DrawerPull? = null,
        screenOriginX: Double = 0.0,
        screenOriginY: Double = 0.0,
        allowSafeAreaBleed: Boolean = false,
    ) {
        var baseModifier = capture
        if (control.shadowColor != null && control.shadowRadius > 0.0) {
            val shape = RoundedCornerShape(control.cornerRadius.dp)
            baseModifier = baseModifier.shadow(
                elevation = control.shadowRadius.dp,
                shape = shape,
                ambientColor = control.shadowColor,
                spotColor = control.shadowColor,
            )
        }
        if (control.rotation != 0.0 || control.scaleX != 1.0 || control.scaleY != 1.0) {
            baseModifier = baseModifier.graphicsLayer(
                rotationZ = control.rotation.toFloat(),
                scaleX = control.scaleX.toFloat(),
                scaleY = control.scaleY.toFloat(),
            )
        }
        val clipCmds = control.clipCommands
        if (clipCmds != null && clipCmds.isNotEmpty()) {
            val scale = metrics.density.density
            val clipShape = remember(clipCmds, scale) {
                GenericShape { _, _ ->
                    addPath(buildComposePath(clipCmds, scale, 0f, 0f))
                }
            }
            baseModifier = baseModifier.clip(clipShape)
        }
        if (control.blurRadius > 0.1f) {
            baseModifier = baseModifier.blur(control.blurRadius.dp)
        }
        baseModifier = baseModifier.alpha(relativeOpacity(control.opacity)).semantics {
            if (control.accessibilityLabel.isNotEmpty()) contentDescription = control.accessibilityLabel
            if (control.accessibilityHidden) hideFromAccessibility()
        }
        val style = control.font.style()
        val resolvedDark = control.dark ?: LocalCrossSwiftDark.current

        CompositionLocalProvider(
            LocalCrossSwiftDark provides resolvedDark,
            LocalParentOpacity provides control.opacity,
            LocalGlassBackdrop provides backdrop,
            LocalGlassSource provides when (control.kind) {
                "sheet", "popover" -> LocalWindowSource.current
                else -> pageGlass
            },
        ) {
        when (control.kind) {
            "scroll" -> {
                val hasTitle = control.styleName == "navigationTitle"
                val vScroll = (if (hasTitle) LocalNavigationScroll.current else null) ?: rememberScrollState()
                val hScroll = rememberScrollState()
                val densityPx = metrics.density.density
                LaunchedEffect(control.scrollOffsetY) {
                    if (control.scrollVertical && control.scrollOffsetY > 0.0) {
                        val targetPx = (control.scrollOffsetY * densityPx).roundToInt()
                        if (kotlin.math.abs(vScroll.value - targetPx) > 2) {
                            vScroll.scrollTo(targetPx)
                        }
                    }
                }
                LaunchedEffect(control.scrollOffsetX) {
                    if (control.scrollHorizontal && control.scrollOffsetX > 0.0) {
                        val targetPx = (control.scrollOffsetX * densityPx).roundToInt()
                        if (kotlin.math.abs(hScroll.value - targetPx) > 2) {
                            hScroll.scrollTo(targetPx)
                        }
                    }
                }
                var scrollMod = baseModifier.fillMaxSize()
                if (bleed.isNonZero && control.background != null && control.background.alpha > 0f) {
                    scrollMod = scrollMod.background(control.background)
                }
                scrollMod = scrollMod.clipToBounds()
                if (control.scrollVertical && (bleed.top > 0 || bleed.bottom > 0)) {
                    scrollMod = scrollMod.scrollEdgeEffect(
                        top = bleed.top.dp, drawer = bleed.drawer.dp, bottom = bleed.bottom.dp,
                        title = if (hasTitle) control.intValue.dp else 0.dp, scroll = vScroll,
                        surface = if (resolvedDark) Color.Black else Color(0xFFF2F2F7),
                    )
                }
                // A sheet disables input on the underlying page. Keep the scroll
                // layout mounted so its content and navigation title stay in sync.
                val dismissMode = control.scrollDismissesKeyboard
                if (dismissMode == "immediately" || dismissMode == "interactively") {
                    val focusManager = LocalFocusManager.current
                    val keyboardController = LocalSoftwareKeyboardController.current
                    val dismissConnection = remember(focusManager, keyboardController, this) {
                        object : NestedScrollConnection {
                            override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
                                if (source == NestedScrollSource.UserInput &&
                                    (kotlin.math.abs(available.x) > 0.5f || kotlin.math.abs(available.y) > 0.5f)
                                ) {
                                    focusManager.clearFocus()
                                    keyboardController?.hide()
                                    hideSoftKeyboard()
                                }
                                return Offset.Zero
                            }
                        }
                    }
                    scrollMod = scrollMod.nestedScroll(dismissConnection)
                }
                if (control.scrollVertical) {
                    if (drawerPull != null) scrollMod = scrollMod.nestedScroll(drawerPull)
                    scrollMod = scrollMod.verticalScroll(vScroll, enabled = control.enabled)
                    if (drawerPull != null) {
                        scrollMod = scrollMod.graphicsLayer { translationY = drawerPull.displacement }
                    }
                }
                if (control.scrollHorizontal) {
                    scrollMod = scrollMod.horizontalScroll(hScroll, enabled = control.enabled)
                }
                val contentW = (control.contentWidth.coerceAtLeast(control.width) + bleed.left + bleed.right).dp
                val contentH = (control.contentHeight.coerceAtLeast(control.height) + bleed.bottom).dp
                Column(modifier = scrollMod) {
                    if (bleed.top > bleed.drawer) Spacer(Modifier.height((bleed.top - bleed.drawer).dp))
                    if (hasTitle) {
                        // Keep the scroll extent stable when the inline label takes over.
                        val titleSpace = Modifier.height(control.intValue.dp)
                        if (isNavigationTitleCollapsed(vScroll, control.intValue, densityPx)) {
                            Spacer(titleSpace)
                        } else {
                            NavigationLargeTitle(control.title.orEmpty(), titleSpace)
                        }
                    }
                    if (bleed.drawer > 0) Spacer(Modifier.height(bleed.drawer.dp))
                    RenderNodeList(
                        nodes = control.children,
                        metrics = metrics,
                        modifier = Modifier.width(contentW).height(contentH),
                        childOffsetX = bleed.left,
                        allowSafeAreaBleed = false,
                    )
                }
            }

            "tabContent" -> {
                val tabs = rememberSaveableStateHolder()
                // Keep one live capture node while SaveableStateProvider swaps the tab subtree.
                Box(baseModifier.fillMaxSize().clipToBounds()) {
                    tabs.SaveableStateProvider(control.intValue) {
                        RenderNodeList(
                            nodes = control.children,
                            metrics = metrics,
                            modifier = Modifier.fillMaxSize(),
                            screenOriginX = screenOriginX,
                            screenOriginY = screenOriginY,
                            childOffsetX = bleed.left,
                            childOffsetY = bleed.top,
                            containerHeight = control.height,
                            bottomOverlap = bleed.bottom,
                            allowSafeAreaBleed = allowSafeAreaBleed,
                        )
                    }
                }
            }

            "clip" -> {
                val clipMod = if (control.cornerRadius > 0.0) {
                    baseModifier.fillMaxSize().clip(RoundedCornerShape(control.cornerRadius.dp))
                } else {
                    baseModifier.fillMaxSize().clipToBounds()
                }
                Box(modifier = clipMod) {
                    RenderNodeList(
                        nodes = control.children,
                        metrics = metrics,
                        modifier = Modifier.fillMaxSize(),
                        screenOriginX = screenOriginX,
                        screenOriginY = screenOriginY,
                        childOffsetX = bleed.left,
                        childOffsetY = bleed.top,
                        allowSafeAreaBleed = allowSafeAreaBleed && control.cornerRadius == 0.0,
                    )
                }
            }

            "group" -> {
                Box(modifier = baseModifier.fillMaxSize()) {
                    RenderNodeList(
                        nodes = control.children,
                        metrics = metrics,
                        modifier = Modifier.fillMaxSize(),
                        screenOriginX = screenOriginX,
                        screenOriginY = screenOriginY,
                        allowSafeAreaBleed = allowSafeAreaBleed,
                    )
                }
            }

            "shape", "glassRim" -> {
                val fill = control.background ?: control.color.takeIf { it != Color.Unspecified }
                val stroke = if (control.kind == "glassRim" && LocalGlassRenderer.current != null)
                    null else control.borderColor
                val borderW = control.borderWidth
                val radiusDp = control.cornerRadius

                val strokePx = with(metrics.density) { borderW.dp.toPx() }
                val radiusPx = with(metrics.density) { radiusDp.dp.toPx() }
                val shapeModifier = if (control.backdropBlurRadius > 0f && backdrop != null) {
                    baseModifier.clip(RoundedCornerShape(radiusDp.dp))
                        .glassBackdrop(backdrop, control.backdropBlurRadius.dp)
                } else baseModifier
                Canvas(modifier = shapeModifier.fillMaxSize()) {
                    val cr = CornerRadius(radiusPx, radiusPx)
                    if (fill != null && fill.alpha > 0f) {
                        drawRoundRect(color = fill, size = size, cornerRadius = cr, style = Fill)
                    }
                    if (stroke != null && stroke.alpha > 0f && strokePx > 0f) {
                        drawRoundRect(color = stroke, size = size, cornerRadius = cr, style = Stroke(width = strokePx))
                    }
                }
            }

            "divider" -> {
                RenderDivider(modifier = baseModifier)
            }

            "checkbox" -> {
                RenderCheckbox(
                    checked = control.boolValue,
                    enabled = control.enabled,
                    tint = control.tint,
                    modifier = baseModifier,
                    onCheckedChange = { checked ->
                        if (handle != 0L) update(nativeBoolInput(handle, control.id, checked))
                    },
                )
            }

            "menu" -> {
                RenderMenu(
                    title = control.title ?: "",
                    items = control.items,
                    selectedIndex = control.intValue,
                    enabled = control.enabled,
                    tint = control.tint,
                    modifier = baseModifier,
                    onSelect = { idx ->
                        if (handle != 0L) update(nativeIntInput(handle, control.id, idx))
                    },
                )
            }

            "navStack" -> {
                val pageKey = control.subtitle ?: "0"
                val depth = control.intValue
                val darkNav = control.dark ?: LocalCrossSwiftDark.current
                val pageBg = if (darkNav) Color.Black else Color(0xFFF2F2F7)
                val rootBg = if (LocalSheetSurface.current) Color.Transparent else pageBg
                val navController = rememberNavController()
                val navBackStackEntry by navController.currentBackStackEntryAsState()
                val pageCache = remember { mutableStateMapOf<String, List<Control>>() }
                // Save the Swift page keys with the NavController. Otherwise returning to a
                // tab with a restored detail route pushes that same detail a second time.
                val depthStack = rememberSaveable { arrayListOf("0") }
                pageCache[pageKey] = control.children

                // Sync native system Back / predictive back pops from NavHost back into SwiftUI NavigationStack.
                LaunchedEffect(navBackStackEntry) {
                    val entry = navBackStackEntry ?: return@LaunchedEffect
                    val navKey = if (entry.destination.route == "home") {
                        "0"
                    } else {
                        entry.arguments?.getString("key") ?: return@LaunchedEffect
                    }
                    if (navKey != pageKey) {
                        val idx = depthStack.lastIndexOf(navKey)
                        if (idx >= 0 && idx < depthStack.lastIndex) {
                            val poppedCount = depthStack.lastIndex - idx
                            repeat(poppedCount) { depthStack.removeAt(depthStack.lastIndex) }
                            repeat(poppedCount) {
                                if (handle != 0L) update(nativeBack(handle, control.id))
                            }
                        }
                    }
                }

                // Sync SwiftUI NavigationStack push / in-app Back button changes into NavHost.
                LaunchedEffect(pageKey, depth) {
                    val entry = navController.currentBackStackEntry
                    val currentKey = if (entry?.destination?.route == "home") {
                        "0"
                    } else {
                        entry?.arguments?.getString("key") ?: "0"
                    }
                    if (pageKey == currentKey && depth == depthStack.size - 1) return@LaunchedEffect

                    if (depth == 0 || pageKey == "0") {
                        if (depthStack.size > 1 || currentKey != "0") {
                            depthStack.clear()
                            depthStack.add("0")
                            if (!navController.popBackStack("home", inclusive = false)) {
                                while (navController.previousBackStackEntry != null) {
                                    navController.popBackStack()
                                }
                            }
                        }
                    } else if (depth > depthStack.size - 1) {
                        depthStack.add(pageKey)
                        // All details share a route template. Single-top would replace
                        // the preceding detail and make system Back skip a level.
                        navController.navigate("detail/${Uri.encode(pageKey)}")
                    } else if (depth < depthStack.size - 1) {
                        while (depthStack.size - 1 > depth && depthStack.size > 1) {
                            depthStack.removeAt(depthStack.lastIndex)
                            navController.popBackStack()
                        }
                    } else if (pageKey != currentKey) {
                        depthStack[depthStack.lastIndex] = pageKey
                        navController.navigate("detail/${Uri.encode(pageKey)}") {
                            popUpTo("detail/{key}") { inclusive = true }
                        }
                    }
                }

                val renderPage: @Composable (String) -> Unit = { key ->
                    CompositionLocalProvider(LocalNavigationScroll provides rememberScrollState()) {
                        Box(modifier = Modifier.fillMaxSize().background(if (key == "0") rootBg else pageBg)) {
                            RenderNodeList(
                                nodes = pageCache[key] ?: emptyList(),
                                metrics = metrics,
                                modifier = Modifier.fillMaxSize(),
                                screenOriginX = screenOriginX,
                                screenOriginY = screenOriginY,
                                childOffsetX = bleed.left,
                                childOffsetY = bleed.top,
                                containerHeight = control.height,
                                bottomOverlap = bleed.bottom,
                                allowSafeAreaBleed = allowSafeAreaBleed,
                            )
                        }
                    }
                }
                // Let NavHost seek the same transitions for predictive back, including
                // a cancelled gesture. Only a committed pop changes the Swift path.
                val direction = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1 else 1
                NavHost(
                    navController = navController,
                    enterTransition = { slideInHorizontally(tween(340)) { direction * it } },
                    exitTransition = { slideOutHorizontally(tween(340)) { -direction * it / 3 } },
                    popEnterTransition = { slideInHorizontally(tween(310)) { -direction * it / 3 } },
                    popExitTransition = { slideOutHorizontally(tween(310)) { direction * it } },
                    startDestination = "home",
                    modifier = baseModifier.fillMaxSize().background(rootBg),
                ) {
                    composable("home") { renderPage("0") }
                    composable("detail/{key}") { entry ->
                        renderPage(entry.arguments?.getString("key") ?: "0")
                    }
                }
            }

            "listItem" -> {
                // Only extend a row action through the 12dp vertical list insets.
                // A wide button inside a taller row keeps its own hit and press bounds.
                val hitNode = control.children.singleOrNull {
                    it.kind == "hitArea" && it.width >= control.width * 0.7 &&
                        it.height + 24.0 >= control.height
                }
                val clickModifier = if (hitNode != null && hitNode.enabled) {
                    baseModifier
                        .fillMaxSize()
                        .clickable {
                            if (handle != 0L) update(nativeTap(handle, hitNode.id))
                        }
                } else {
                    baseModifier.fillMaxSize()
                }
                Box(modifier = clickModifier) {
                    RenderNodeList(
                        nodes = if (hitNode != null) control.children.filter { it !== hitNode } else control.children,
                        metrics = metrics,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }

            "sheet" -> {
                val sheetDark = control.dark
                    ?: control.children.firstNotNullOfOrNull { it.dark }
                    ?: LocalCrossSwiftDark.current
                val isFullScreen = control.styleName == "fullScreenCover"
                if (isFullScreen) {
                    CompositionLocalProvider(LocalCrossSwiftDark provides sheetDark) {
                        RenderFullScreenCover(
                            dark = sheetDark,
                            onDismiss = {
                                if (handle != 0L) update(nativeDismissPresentation(handle))
                            },
                        ) {
                            RenderNodeList(
                                nodes = control.children,
                                metrics = metrics,
                                modifier = Modifier.fillMaxSize(),
                            )
                        }
                    }
                } else {
                    val maxSheetW = if (viewportWidthDp > 0.0) viewportWidthDp else control.contentWidth
                    val minSheetW = 280.0.coerceAtMost(maxSheetW)
                    val sheetW = control.contentWidth.coerceIn(minSheetW, maxSheetW).dp
                    CompositionLocalProvider(
                        LocalCrossSwiftDark provides sheetDark,
                        LocalSheetSurface provides true,
                        LocalGlassBackdrop provides null,
                    ) {
                        RenderSheet(
                            dark = sheetDark,
                            backdrop = backdrop,
                            background = control.background,
                            sheetWidth = sheetW,
                            detentCount = control.items.size,
                            selectedDetentIndex = control.intValue,
                            showsDragIndicator = control.boolValue,
                            contentHeightDp = control.contentHeight,
                            onResize = { delta, ended ->
                                if (handle != 0L) update(nativeDoubleInput(handle, control.id, delta.toDouble(), ended))
                            },
                            onSelectDetent = { idx ->
                                if (handle != 0L) update(nativeIntInput(handle, control.id, idx))
                            },
                            onDismiss = {
                                if (handle != 0L) update(nativeDismissPresentation(handle))
                            },
                        ) { resolvedHeightDp ->
                            RenderNodeList(
                                nodes = control.children,
                                metrics = metrics,
                                modifier = Modifier.width(sheetW).height(resolvedHeightDp),
                            )
                        }
                    }
                }
            }

            "gradient" -> {
                val colors = control.gradientColors
                val stops = control.gradientStops
                val radiusPx = with(metrics.density) { control.cornerRadius.dp.toPx() }
                Canvas(modifier = baseModifier.fillMaxSize()) {
                    if (colors.size >= 2) {
                        val colorStops = if (stops.size == colors.size) {
                            Array(colors.size) { i -> stops[i].toFloat() to colors[i] }
                        } else null
                        val brush = when (control.gradientKind) {
                            "radial" -> {
                                val center = Offset(
                                    control.gradientStartX.toFloat() * size.width,
                                    control.gradientStartY.toFloat() * size.height,
                                )
                                val radius = max(
                                    1f,
                                    if (control.gradientEndX > 0.0) {
                                        with(metrics.density) { control.gradientEndX.dp.toPx() }
                                    } else {
                                        max(size.width, size.height) * 0.5f
                                    },
                                )
                                if (colorStops != null) {
                                    Brush.radialGradient(colorStops = colorStops, center = center, radius = radius)
                                } else {
                                    Brush.radialGradient(colors = colors, center = center, radius = radius)
                                }
                            }
                            "angular" -> {
                                val center = Offset(
                                    control.gradientStartX.toFloat() * size.width,
                                    control.gradientStartY.toFloat() * size.height,
                                )
                                if (colorStops != null) {
                                    Brush.sweepGradient(colorStops = colorStops, center = center)
                                } else {
                                    Brush.sweepGradient(colors = colors, center = center)
                                }
                            }
                            else -> {
                                val start = Offset(
                                    control.gradientStartX.toFloat() * size.width,
                                    control.gradientStartY.toFloat() * size.height,
                                )
                                val end = Offset(
                                    control.gradientEndX.toFloat() * size.width,
                                    control.gradientEndY.toFloat() * size.height,
                                )
                                if (colorStops != null) {
                                    Brush.linearGradient(colorStops = colorStops, start = start, end = end)
                                } else {
                                    Brush.linearGradient(colors = colors, start = start, end = end)
                                }
                            }
                        }
                        val cr = CornerRadius(radiusPx, radiusPx)
                        drawRoundRect(brush = brush, size = size, cornerRadius = cr, style = Fill)
                    }
                }
            }

            "vector" -> {
                val bounds = control.vectorBounds
                val layers = control.vectorLayers
                if (bounds != null && bounds.size == 4 && !layers.isNullOrEmpty()) {
                    Canvas(modifier = baseModifier.fillMaxSize()) {
                        val vbX = bounds[0].toFloat()
                        val vbY = bounds[1].toFloat()
                        val vbW = bounds[2].toFloat().coerceAtLeast(0.001f)
                        val vbH = bounds[3].toFloat().coerceAtLeast(0.001f)
                        val scale = min(size.width / vbW, size.height / vbH)
                        val tx = (size.width - vbW * scale) / 2f - vbX * scale
                        val ty = (size.height - vbH * scale) / 2f - vbY * scale

                        var idx = 0
                        while (idx < layers.size) {
                            val layer = layers[idx]
                            val fillColor = layer.fill
                            if (fillColor != null && fillColor.alpha > 0f && (layer.stroke == null || layer.stroke.alpha <= 0f)) {
                                val combined = Path().apply { fillType = PathFillType.EvenOdd }
                                appendComposePath(combined, layer.commands, scale, tx, ty)
                                var next = idx + 1
                                while (next < layers.size) {
                                    val cand = layers[next]
                                    if (cand.fill == fillColor && (cand.stroke == null || cand.stroke.alpha <= 0f)) {
                                        appendComposePath(combined, cand.commands, scale, tx, ty)
                                        next += 1
                                    } else {
                                        break
                                    }
                                }
                                drawPath(path = combined, color = fillColor, style = Fill)
                                idx = next
                                continue
                            }
                            val path = buildComposePath(layer.commands, scale, tx, ty)
                            if (fillColor != null && fillColor.alpha > 0f) {
                                path.fillType = PathFillType.EvenOdd
                                drawPath(path = path, color = fillColor, style = Fill)
                            }
                            if (layer.stroke != null && layer.stroke.alpha > 0f) {
                                val sw = (layer.strokeWidth.toFloat().coerceAtLeast(1f) * scale)
                                val effect = layer.dash?.takeIf { it.isNotEmpty() }?.let { pattern ->
                                    PathEffect.dashPathEffect(
                                        pattern.map { (it * scale).toFloat() }.toFloatArray(),
                                        0f,
                                    )
                                }
                                drawPath(
                                    path = path,
                                    color = layer.stroke,
                                    style = Stroke(
                                        width = sw,
                                        cap = StrokeCap.Round,
                                        join = StrokeJoin.Round,
                                        pathEffect = effect,
                                    ),
                                )
                            }
                            idx += 1
                        }
                    }
                } else {
                    Box(modifier = baseModifier.fillMaxSize())
                }
            }

            "image" -> {
                val path = control.imagePath
                val scale = metrics.density.density
                val bitmap = when {
                    path == null -> null
                    path.startsWith(MEM_IMAGE_PREFIX) -> rememberMemoryImage(
                        path,
                        (control.width * scale).roundToInt(),
                        (control.height * scale).roundToInt(),
                    )
                    !path.startsWith("sf://") -> remember(path) {
                        BitmapFactory.decodeFile(path)?.asImageBitmap()
                    }
                    else -> null
                }
                if (bitmap != null) {
                    Image(
                        bitmap = bitmap,
                        contentDescription = control.accessibilityLabel.ifEmpty { null },
                        modifier = baseModifier.fillMaxSize(),
                        contentScale = ContentScale.Fit,
                    )
                } else {
                    Box(modifier = baseModifier.fillMaxSize())
                }
            }

            "hitArea" -> {
                // Disabled controls must not keep a clickable node in the
                // Compose tree: hidden `.allowsHitTesting(false)` overlays were
                // still intercepting taps meant for the page beneath them.
                val modifier = if (control.enabled && control.button) {
                    // Swift ButtonStyle owns the fill, shape and opacity of its pressed face.
                    // Keep only the keyboard focus ring on the transparent hit target.
                    val source = remember(control.id) { MutableInteractionSource() }
                    val pressed by source.collectIsPressedAsState()
                    if (pressed) {
                        DisposableEffect(control.id) {
                            if (handle != 0L) update(nativePress(handle, control.id, true))
                            onDispose {
                                if (handle != 0L) update(nativePress(handle, control.id, false))
                            }
                        }
                    }
                    baseModifier.fillMaxSize().clickable(
                        interactionSource = source,
                        indication = SwiftUIPressIndication(highlight = false),
                    ) {
                        if (handle != 0L) update(nativeTap(handle, control.id))
                    }
                } else if (control.enabled) {
                    baseModifier.fillMaxSize().clickable {
                        if (handle != 0L) update(nativeTap(handle, control.id))
                    }
                } else {
                    baseModifier.fillMaxSize()
                }
                Box(modifier = modifier)
            }

            "contextAnchor" -> {
                val originX by rememberUpdatedState(control.minValue)
                val originY by rememberUpdatedState(control.maxValue)
                val input = if (!control.enabled) Modifier else Modifier.pointerInput(control.id) {
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        val held = awaitLongPressOrCancellation(down.id) ?: return@awaitEachGesture
                        held.consume()
                        if (handle != 0L) update(nativeDrag(handle, control.id, 9,
                            originX + held.position.x / density, originY + held.position.y / density))
                        do {
                            val event = awaitPointerEvent(androidx.compose.ui.input.pointer.PointerEventPass.Initial)
                            event.changes.forEach { it.consume() }
                        } while (event.changes.any { it.pressed })
                    }
                }
                RenderNodeList(control.children, metrics, baseModifier.fillMaxSize().then(input),
                    screenOriginX, screenOriginY)
            }

            "dragArea" -> {
                val densityScale = metrics.density.density.toDouble()
                // The view can move under the pointer. Keep the same gesture coroutine
                // while translating samples with the latest frame.
                val originX by rememberUpdatedState(control.minValue)
                val originY by rememberUpdatedState(control.maxValue)
                val supportsMagnify = control.magnifiable
                val dragModifier = if (control.enabled) {
                    Modifier.pointerInput(control.id, densityScale, supportsMagnify) {
                        awaitEachGesture {
                            val down = awaitFirstDown(requireUnconsumed = false)
                            var lastX = originX + down.position.x / densityScale
                            var lastY = originY + down.position.y / densityScale
                            var dragStarted = true
                            var pinchActive = false
                            var initialSpan = 1f
                            var lastScale = 1.0
                            var lastPinchTimeMs = System.currentTimeMillis()
                            var lastCenterX = lastX
                            var lastCenterY = lastY

                            if (handle != 0L) {
                                update(nativeDrag(handle, control.id, 2, lastX, lastY))
                            }

                            do {
                                val event = awaitPointerEvent()
                                val pressed = event.changes.filter { it.pressed }
                                if (supportsMagnify && pressed.size >= 2) {
                                    val p0 = pressed[0].position
                                    val p1 = pressed[1].position
                                    val span = (p1 - p0).getDistance().coerceAtLeast(1f)
                                    val mid = (p0 + p1) * 0.5f
                                    lastCenterX = originX + mid.x / densityScale
                                    lastCenterY = originY + mid.y / densityScale
                                    val nowMs = System.currentTimeMillis()
                                    if (!pinchActive) {
                                        // The Swift renderer cancels the initial drag when the pinch begins.
                                        dragStarted = false
                                        pinchActive = true
                                        initialSpan = span
                                        lastScale = 1.0
                                        lastPinchTimeMs = nowMs
                                        if (handle != 0L) {
                                            update(
                                                nativeMagnify(
                                                    handle,
                                                    control.id,
                                                    0,
                                                    1.0,
                                                    0.0,
                                                    lastCenterX,
                                                    lastCenterY,
                                                )
                                            )
                                        }
                                    } else {
                                        val scale = (span / initialSpan).toDouble().coerceAtLeast(0.01)
                                        val dtSec = ((nowMs - lastPinchTimeMs).coerceAtLeast(1L)) / 1000.0
                                        val velocity = (scale - lastScale) / dtSec
                                        lastScale = scale
                                        lastPinchTimeMs = nowMs
                                        pressed.forEach { it.consume() }
                                        if (handle != 0L) {
                                            update(
                                                nativeMagnify(
                                                    handle,
                                                    control.id,
                                                    1,
                                                    scale,
                                                    velocity,
                                                    lastCenterX,
                                                    lastCenterY,
                                                )
                                            )
                                        }
                                    }
                                } else if (pinchActive) {
                                    pinchActive = false
                                    if (handle != 0L) {
                                        update(
                                            nativeMagnify(
                                                handle,
                                                control.id,
                                                2,
                                                lastScale,
                                                0.0,
                                                lastCenterX,
                                                lastCenterY,
                                            )
                                        )
                                    }
                                } else {
                                    val change = event.changes.firstOrNull { it.id == down.id }
                                        ?: event.changes.firstOrNull()
                                    if (change != null) {
                                        lastX = originX + change.position.x / densityScale
                                        lastY = originY + change.position.y / densityScale
                                        if (change.pressed && dragStarted) {
                                            if ((change.position - down.position).getDistance() > 2f) {
                                                change.consume()
                                            }
                                            if (handle != 0L) {
                                                update(nativeDrag(handle, control.id, 1, lastX, lastY))
                                            }
                                        }
                                    }
                                }
                            } while (event.changes.any { it.pressed })

                            if (pinchActive) {
                                if (handle != 0L) {
                                    update(
                                        nativeMagnify(
                                            handle,
                                            control.id,
                                            2,
                                            lastScale,
                                            0.0,
                                            lastCenterX,
                                            lastCenterY,
                                        )
                                    )
                                }
                            } else if (dragStarted) {
                                if (handle != 0L) {
                                    update(nativeDrag(handle, control.id, 3, lastX, lastY))
                                }
                            }
                        }
                    }
                } else {
                    Modifier
                }
                Box(modifier = baseModifier.fillMaxSize().then(dragModifier))
            }

            "switch" -> {
                RenderSwitch(
                    checked = control.boolValue,
                    enabled = control.enabled,
                    tint = control.tint,
                    modifier = baseModifier,
                    onCheckedChange = { checked ->
                        if (handle != 0L) update(nativeBoolInput(handle, control.id, checked))
                    },
                )
            }

            "slider" -> {
                RenderSlider(
                    dark = control.dark ?: LocalCrossSwiftDark.current,
                    value = control.doubleValue,
                    minValue = control.minValue,
                    maxValue = control.maxValue,
                    stepValue = control.stepValue,
                    enabled = control.enabled,
                    tint = control.tint,
                    modifier = baseModifier,
                    onValueChange = { value, ended ->
                        if (handle != 0L) update(nativeDoubleInput(handle, control.id, value, ended))
                    },
                )
            }

            "segmented" -> {
                RenderSegmentedControl(
                    items = control.items,
                    selectedIndex = control.intValue,
                    enabled = control.enabled,
                    modifier = baseModifier,
                    onSelect = { idx ->
                        if (handle != 0L) update(nativeIntInput(handle, control.id, idx))
                    },
                )
            }

            "wheelPicker" -> {
                RenderWheelPicker(
                    items = control.items,
                    selectedIndex = control.intValue,
                    enabled = control.enabled,
                    modifier = baseModifier,
                    onSelect = { idx ->
                        if (handle != 0L) update(nativeIntInput(handle, control.id, idx))
                    },
                )
            }

            "stepper" -> {
                RenderStepper(
                    enabled = control.enabled,
                    modifier = baseModifier,
                    onStep = { delta ->
                        if (handle != 0L) update(nativeStepInput(handle, control.id, delta))
                    },
                )
            }

            "searchField" -> {
                RenderSearchBar(
                    dark = control.dark ?: LocalCrossSwiftDark.current,
                    text = control.text,
                    placeholder = control.placeholder ?: control.title,
                    placement = control.styleName ?: "automatic",
                    isActive = control.boolValue,
                    keyboardType = control.keyboardType,
                    autocapitalization = control.autocapitalization,
                    enabled = control.enabled,
                    modifier = baseModifier,
                    onValueChange = { newText ->
                        if (handle != 0L) update(nativeTextInput(handle, control.id, newText))
                    },
                    onActiveChange = { active ->
                        if (handle != 0L) update(nativeBoolInput(handle, control.id, active))
                    },
                    onSubmit = {
                        if (handle != 0L) update(nativeSubmit(handle, control.id))
                    },
                )
            }

            "datePicker", "timePicker" -> {
                val components = control.subtitle ?: if (control.kind == "timePicker") "hourAndMinute" else "dateAndTime"
                val hasBounds = control.maxValue > control.minValue && control.maxValue > 1000.0
                RenderDatePicker(
                    title = control.title ?: "",
                    epochSeconds = control.doubleValue,
                    minEpochSeconds = if (hasBounds && control.minValue > 0.0) control.minValue else null,
                    maxEpochSeconds = if (hasBounds) control.maxValue else null,
                    components = components,
                    styleName = control.styleName ?: "compact",
                    enabled = control.enabled,
                    tint = control.tint,
                    modifier = baseModifier,
                    onDateChange = { newEpoch ->
                        if (handle != 0L) update(nativeDoubleInput(handle, control.id, newEpoch, true))
                    },
                )
            }

            "confirmationDialog" -> {
                RenderConfirmationDialog(
                    width = control.width.coerceAtLeast(1.0).dp,
                    height = control.height.coerceAtLeast(1.0).dp,
                    title = control.title ?: "",
                    message = control.subtitle ?: "",
                    actions = control.alertActions,
                    onAction = { idx ->
                        if (handle != 0L) {
                            val act = control.alertActions.getOrNull(idx)
                            if (act != null && act.actionId != 0L) {
                                update(nativeTap(handle, act.actionId))
                            } else {
                                update(nativeIntInput(handle, control.id, idx))
                            }
                        }
                    },
                    onDismiss = {
                        if (handle != 0L) update(nativeDismissPresentation(handle))
                    },
                )
            }

            "popover" -> {
                val popW = control.contentWidth.coerceAtLeast(control.width).coerceAtLeast(120.0).dp
                val popH = control.contentHeight.coerceAtLeast(control.height).coerceAtLeast(48.0).dp
                RenderPopover(
                    contentWidth = popW,
                    contentHeight = popH,
                    onDismiss = {
                        if (handle != 0L) update(nativeDismissPresentation(handle))
                    },
                ) {
                    RenderNodeList(
                        nodes = control.children,
                        metrics = metrics,
                        modifier = Modifier.width(popW).height(popH),
                    )
                }
            }

            "disclosureHeader" -> {
                RenderDisclosureHeader(
                    expanded = control.boolValue,
                    enabled = control.enabled,
                    modifier = baseModifier,
                    onToggle = {
                        if (handle != 0L) update(nativeTap(handle, control.id))
                    },
                ) {
                    RenderNodeList(
                        nodes = control.children,
                        metrics = metrics,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }

            "progressLinear" -> {
                RenderLinearProgress(
                    progress = control.doubleValue,
                    tint = control.tint,
                    modifier = baseModifier,
                )
            }

            "progressCircular" -> {
                RenderCircularProgress(
                    tint = control.tint,
                    modifier = baseModifier,
                )
            }

            "navBar" -> {
                val leadingSlotNode = control.children.firstOrNull { it.kind == "navBarLeading" }
                val principalSlotNode = control.children.firstOrNull { it.kind == "navBarPrincipal" }
                val trailingSlotNode = control.children.firstOrNull { it.kind == "navBarTrailing" }
                val legacyHoisted = control.children.filter {
                    it.kind != "navBarLeading" && it.kind != "navBarPrincipal" && it.kind != "navBarTrailing"
                }

                val leadingSlot: (@Composable () -> Unit)? = leadingSlotNode?.takeIf { it.children.isNotEmpty() }?.let { slot ->
                    {
                        Box(
                            modifier = Modifier
                                .width(slot.contentWidth.coerceAtLeast(slot.width).coerceAtLeast(24.0).dp)
                                .height(slot.contentHeight.coerceAtLeast(slot.height).coerceAtLeast(28.0).dp),
                        ) {
                            RenderNodeList(
                                nodes = slot.children,
                                metrics = metrics,
                                modifier = Modifier.fillMaxSize(),
                            )
                        }
                    }
                }
                val principalSlot: (@Composable () -> Unit)? = principalSlotNode?.takeIf { it.children.isNotEmpty() }?.let { slot ->
                    {
                        Box(
                            modifier = Modifier
                                .width(slot.contentWidth.coerceAtLeast(slot.width).coerceAtLeast(24.0).dp)
                                .height(slot.contentHeight.coerceAtLeast(slot.height).coerceAtLeast(28.0).dp),
                        ) {
                            RenderNodeList(
                                nodes = slot.children,
                                metrics = metrics,
                                modifier = Modifier.fillMaxSize(),
                            )
                        }
                    }
                }
                val actionsSlot: (@Composable () -> Unit)? = when {
                    trailingSlotNode != null && trailingSlotNode.children.isNotEmpty() -> {
                        {
                            Box(
                                modifier = Modifier
                                    .width(trailingSlotNode.contentWidth.coerceAtLeast(trailingSlotNode.width).coerceAtLeast(24.0).dp)
                                    .height(trailingSlotNode.contentHeight.coerceAtLeast(trailingSlotNode.height).coerceAtLeast(28.0).dp),
                            ) {
                                RenderNodeList(
                                    nodes = trailingSlotNode.children,
                                    metrics = metrics,
                                    modifier = Modifier.fillMaxSize(),
                                )
                            }
                        }
                    }
                    legacyHoisted.isNotEmpty() && control.contentWidth > 0.0 && control.contentHeight > 0.0 -> {
                        {
                            Box(
                                modifier = Modifier
                                    .padding(end = 8.dp)
                                    .width(control.contentWidth.dp)
                                    .height(control.contentHeight.dp),
                            ) {
                                RenderNodeList(
                                    nodes = legacyHoisted,
                                    metrics = metrics,
                                    modifier = Modifier.fillMaxSize(),
                                )
                            }
                        }
                    }
                    else -> null
                }

                val hideInlineTitle = control.styleName == "collapsible" &&
                    !isNavigationTitleCollapsed(LocalNavigationScroll.current, control.intValue, metrics.density.density)
                val leadingWidth = leadingSlotNode?.width ?: 0.0
                val trailingWidth = trailingSlotNode?.width ?: if (actionsSlot != null) control.contentWidth else 0.0
                val titleInset = maxOf(leadingWidth, trailingWidth)
                RenderNavigationBar(
                    title = if (hideInlineTitle) "" else control.title.orEmpty(),
                    titleInset = if (titleInset > 0.0) (titleInset + 8).dp else 0.dp,
                    titleDisplayMode = control.styleName ?: "inline",
                    topSystemBarInset = bleed.top.dp,
                    startSystemBarInset = bleed.left.dp,
                    endSystemBarInset = bleed.right.dp,
                    modifier = baseModifier,
                    leadingContent = leadingSlot,
                    principalContent = principalSlot,
                    actionsContent = actionsSlot,
                )
            }

            "bottomBar" -> {
                Box(
                    modifier = baseModifier
                        .fillMaxSize()
                        .padding(
                            start = bleed.left.dp,
                            end = bleed.right.dp,
                            bottom = bleed.bottom.dp,
                        ),
                ) {
                    RenderNodeList(
                        nodes = control.children,
                        metrics = metrics,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }

            "keyboardToolbar" -> {
                Box(
                    modifier = baseModifier
                        .fillMaxSize()
                        .imePadding(),
                ) {
                    RenderNodeList(
                        nodes = control.children,
                        metrics = metrics,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }

            "tabBar" -> {
                RenderTabBar(
                    glass = pageGlass,
                    enabled = control.enabled,
                    items = control.items,
                    itemIcons = control.itemIcons,
                    itemIconVectors = control.itemIconVectors,
                    selectedIndex = control.intValue,
                    tint = control.tint,
                    bottomSystemBarInset = bleed.bottom.dp,
                    startSystemBarInset = bleed.left.dp,
                    endSystemBarInset = bleed.right.dp,
                    modifier = baseModifier,
                    onSelect = { idx ->
                        if (control.enabled && handle != 0L) update(nativeIntInput(handle, control.id, idx))
                    },
                )
            }

            "alert" -> {
                RenderAlert(
                    title = control.title ?: "",
                    message = control.subtitle ?: "",
                    actions = control.alertActions,
                    onAction = { idx ->
                        if (handle != 0L) update(nativeIntInput(handle, control.id, idx))
                    },
                    onDismiss = {
                        if (handle != 0L) update(nativeDismissPresentation(handle))
                    },
                )
            }

            "textField" -> {
                RenderTextField(
                    dark = resolvedDark,
                    text = control.text,
                    placeholder = control.placeholder,
                    secure = control.secure,
                    multiline = control.multiline,
                    keyboardType = control.keyboardType,
                    autocapitalization = control.autocapitalization,
                    submitLabel = control.submitLabel,
                    boundFocus = control.boundFocus,
                    onFocusChange = { focused ->
                        if (handle != 0L) update(nativeFocus(handle, control.id, focused))
                    },
                    plain = control.plainTextField,
                    enabled = control.enabled,
                    textColor = control.color,
                    textStyle = style,
                    modifier = baseModifier,
                    onValueChange = { newText ->
                        if (handle != 0L) update(nativeTextInput(handle, control.id, newText))
                    },
                    onSubmit = {
                        if (handle != 0L) update(nativeSubmit(handle, control.id))
                    },
                )
            }

            "semanticButton", "button" -> {
                RenderButton(
                    title = control.title ?: control.text,
                    styleName = control.styleName ?: "plain",
                    role = control.subtitle ?: "",
                    tint = control.tint,
                    textColorOverride = control.color,
                    height = control.height.toFloat(),
                    enabled = control.enabled,
                    modifier = baseModifier,
                    onClick = {
                        if (handle != 0L) update(nativeTap(handle, control.id))
                    },
                )
            }

            "nativeSurface" -> {
                val token = control.intValue
                val isActive = control.boolValue
                val revision = control.stepValue.toInt()
                val holder = remember(token) {
                    activeNativeSurfaces.getOrPut(token) { NativeSurfaceHolder(token) }
                }
                LaunchedEffect(token, isActive, revision) {
                    holder.active = isActive
                    if (isActive && holder.surface != null) {
                        holder.kickImmediate()
                    } else if (!isActive) {
                        holder.cancelPending()
                    }
                }
                DisposableEffect(token) {
                    onDispose {
                        holder.destroySurface()
                        activeNativeSurfaces.remove(token)
                    }
                }
                AndroidView(
                    factory = { ctx ->
                        TextureView(ctx).apply {
                            isOpaque = false
                            isClickable = false
                            isFocusable = false
                            surfaceTextureListener = object : TextureView.SurfaceTextureListener {
                                override fun onSurfaceTextureAvailable(
                                    st: SurfaceTexture,
                                    width: Int,
                                    height: Int,
                                ) {
                                    holder.destroySurface()
                                    val s = Surface(st)
                                    holder.surface = s
                                    val d = metrics.density.density.toDouble().coerceAtLeast(1.0)
                                    if (handle != 0L) {
                                        nativeSurfaceCreated(
                                            handle,
                                            token,
                                            s,
                                            width / d,
                                            height / d,
                                            d,
                                        )
                                    }
                                    if (holder.active) {
                                        holder.kickImmediate()
                                    }
                                }

                                override fun onSurfaceTextureSizeChanged(
                                    st: SurfaceTexture,
                                    width: Int,
                                    height: Int,
                                ) {
                                    val d = metrics.density.density.toDouble().coerceAtLeast(1.0)
                                    if (handle != 0L && holder.surface != null) {
                                        nativeSurfaceChanged(handle, token, width / d, height / d, d)
                                    }
                                    if (holder.active) {
                                        holder.kickImmediate()
                                    }
                                }

                                override fun onSurfaceTextureDestroyed(st: SurfaceTexture): Boolean {
                                    holder.destroySurface()
                                    return true
                                }

                                override fun onSurfaceTextureUpdated(st: SurfaceTexture) {}
                            }
                        }
                    },
                    modifier = baseModifier.fillMaxSize(),
                )
            }

            else -> {
                val lineHeight = if (control.lineSpacing == 0.0) {
                    style.lineHeight
                } else {
                    val naturalHeight = remember(metrics, style) {
                        with(metrics.density) {
                            metrics.measurer.measure("M", style, softWrap = false).size.height.toDp()
                        }
                    }
                    with(metrics.density) {
                        (naturalHeight + control.lineSpacing.dp).coerceAtLeast(0.dp).toSp()
                    }
                }
                val isSingleLine = control.lineLimit == 1
                Text(
                    text = control.text,
                    modifier = baseModifier,
                    color = control.color,
                    style = style,
                    textAlign = control.alignment,
                    lineHeight = lineHeight,
                    softWrap = !isSingleLine,
                    maxLines = control.lineLimit ?: Int.MAX_VALUE,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        }
    }

    private fun parseStringList(arr: JSONArray): List<String> =
        List(arr.length()) { arr.getString(it) }

    private fun assembleControl(key: String): Control? {
        assembledCache[key]?.let { return it }
        val base = nodeCache[key] ?: return null
        val childKeys = childOrderCache[key]
        val assembled = if (childKeys.isNullOrEmpty()) {
            base
        } else {
            val resolvedChildren = ArrayList<Control>(childKeys.size)
            for (childKey in childKeys) {
                assembleControl(childKey)?.let { resolvedChildren.add(it) }
            }
            base.copy(children = resolvedChildren)
        }
        assembledCache[key] = assembled
        return assembled
    }

    private fun assembleList(order: List<String>): List<Control> {
        val out = ArrayList<Control>(order.size)
        for (key in order) {
            assembleControl(key)?.let { out.add(it) }
        }
        return out
    }

    private fun update(snapshot: String?) {
        if (snapshot.isNullOrEmpty()) return
        val trimmed = snapshot.trimStart()
        if (trimmed.startsWith("{")) {
            val env = JSONObject(trimmed)
            val hasAnimations = env.optBoolean("hasActiveAnimations", false)
            val incomingGeneration = if (env.has("sessionGeneration") && !env.isNull("sessionGeneration")) {
                env.optLong("sessionGeneration", -1L)
            } else {
                -1L
            }
            val generationMismatch = incomingGeneration >= 0L &&
                sessionGeneration >= 0L &&
                incomingGeneration != sessionGeneration
            when (env.optString("mode", "")) {
                "noop" -> {
                    if (nodeCache.isEmpty() || generationMismatch) {
                        requestFullSyncIfPossible()
                    }
                    scheduleAnimationFrameIfNeeded(hasAnimations)
                    return
                }
                "full" -> {
                    sessionGeneration = incomingGeneration
                    nodeCache.clear()
                    childOrderCache.clear()
                    assembledCache.clear()
                    env.optJSONObject("upserts")?.let { upserts ->
                        val keys = upserts.keys()
                        while (keys.hasNext()) {
                            val key = keys.next()
                            nodeCache[key] = Control(upserts.getJSONObject(key), key = key)
                        }
                    }
                    env.optJSONObject("childOrders")?.let { orders ->
                        val keys = orders.keys()
                        while (keys.hasNext()) {
                            val key = keys.next()
                            val arr = orders.optJSONArray(key)
                            if (arr != null && arr.length() > 0) {
                                childOrderCache[key] = parseStringList(arr)
                            }
                        }
                    }
                    rootOrder = env.optJSONArray("order")?.let { parseStringList(it) } ?: emptyList()
                    controls = assembleList(rootOrder)
                    refreshRootBackground()
                    scheduleAnimationFrameIfNeeded(hasAnimations)
                    return
                }
                "delta" -> {
                    if (nodeCache.isEmpty() || generationMismatch) {
                        nodeCache.clear()
                        childOrderCache.clear()
                        assembledCache.clear()
                        rootOrder = emptyList()
                        sessionGeneration = -1L
                        requestFullSyncIfPossible()
                        scheduleAnimationFrameIfNeeded(hasAnimations)
                        return
                    }
                    if (incomingGeneration >= 0L) {
                        sessionGeneration = incomingGeneration
                    }
                    val dirtyKeys = HashSet<String>()
                    env.optJSONArray("removes")?.let { removes ->
                        for (i in 0 until removes.length()) {
                            val key = removes.getString(i)
                            nodeCache.remove(key)
                            childOrderCache.remove(key)
                            assembledCache.remove(key)
                            dirtyKeys.add(key)
                        }
                    }
                    env.optJSONObject("upserts")?.let { upserts ->
                        val keys = upserts.keys()
                        while (keys.hasNext()) {
                            val key = keys.next()
                            nodeCache[key] = Control(upserts.getJSONObject(key), key = key)
                            assembledCache.remove(key)
                            dirtyKeys.add(key)
                        }
                    }
                    env.optJSONObject("childOrders")?.let { orders ->
                        val keys = orders.keys()
                        while (keys.hasNext()) {
                            val key = keys.next()
                            val arr = orders.optJSONArray(key)
                            if (arr == null || arr.length() == 0) {
                                childOrderCache.remove(key)
                            } else {
                                childOrderCache[key] = parseStringList(arr)
                            }
                            assembledCache.remove(key)
                            dirtyKeys.add(key)
                        }
                    }
                    childOrderCache.invalidateAncestors(dirtyKeys, assembledCache)
                    env.optJSONArray("order")?.let { rootOrder = parseStringList(it) }
                    controls = assembleList(rootOrder)
                    refreshRootBackground()
                    scheduleAnimationFrameIfNeeded(hasAnimations)
                    return
                }
            }
            val nodes = env.optJSONArray("nodes") ?: JSONArray()
            controls = List(nodes.length()) { Control(nodes.getJSONObject(it)) }
            refreshRootBackground()
            scheduleAnimationFrameIfNeeded(hasAnimations)
        } else {
            val nodes = JSONArray(trimmed)
            controls = List(nodes.length()) { Control(nodes.getJSONObject(it)) }
            refreshRootBackground()
        }
    }

    private fun requestFullSyncIfPossible() {
        if (isRequestingFullSync || handle == 0L || textMetrics == null) return
        isRequestingFullSync = true
        try {
            update(nativeRequestFullSync(handle))
        } finally {
            isRequestingFullSync = false
        }
    }

    private fun refreshRootBackground() {
        val fullBleedBg = controls.firstOrNull {
            it.kind == "shape" &&
                it.x <= 1.0 &&
                it.y <= 1.0 &&
                it.width >= (viewportWidthDp - 4.0).coerceAtLeast(200.0) &&
                it.height >= (viewportHeightDp - 4.0).coerceAtLeast(200.0) &&
                it.background != null &&
                it.background.alpha > 0.5f
        }?.background
        val safeAreaBg = if (fullBleedBg == null) {
            val safeW = (viewportWidthDp - safeLeftInsetDp.value - safeRightInsetDp.value - 4.0).coerceAtLeast(200.0)
            val safeH = (viewportHeightDp - safeTopInsetDp.value - safeBottomInsetDp.value - 4.0).coerceAtLeast(200.0)
            controls.firstOrNull {
                it.kind == "shape" &&
                    it.width >= safeW &&
                    it.height >= safeH &&
                    it.background != null &&
                    it.background.alpha > 0.5f
            }?.background
        } else {
            null
        }
        rootBackground = fullBleedBg ?: safeAreaBg ?: controls.firstOrNull {
            it.kind == "shape" && it.x <= 1.0 && it.y <= 1.0 && it.background != null && it.background.alpha > 0.5f
        }?.background

        val tabBar = controls.firstOrNull { it.kind == "tabBar" }
        var foundAccent: Color? = tabBar?.tint
        var foundDark: Boolean? = tabBar?.dark
        var fallbackDark: Boolean? = null
        if (foundAccent == null || foundDark == null) {
            fun scan(list: List<Control>) {
                for (node in list) {
                    if (fallbackDark == null && node.dark != null) {
                        fallbackDark = node.dark
                    }
                    if (foundDark == null && (node.kind == "navStack" || node.kind == "navBar" || node.kind == "tabBar") && node.dark != null) {
                        foundDark = node.dark
                    }
                    if (foundAccent == null && node.tint != null && node.subtitle != "destructive") {
                        foundAccent = node.tint
                    }
                    if (foundAccent != null && foundDark != null) return
                    if (node.children.isNotEmpty()) scan(node.children)
                    if (foundAccent != null && foundDark != null) return
                }
            }
            scan(controls)
        }
        themeAccent = foundAccent
        themeDark = foundDark ?: fallbackDark
    }

    // Swift calls this during nativeResize/nativeTap. Coordinates return in logical points.
    private fun measureText(text: String, size: Double, family: String, weight: Int): Long {
        val metrics = checkNotNull(textMetrics)
        val style = ControlFont(size, family, weight).style()
        val measured = metrics.measurer.measure(text, style, softWrap = false).size
        val width = measured.width / metrics.density.density
        val height = measured.height / metrics.density.density
        return width.toRawBits().toLong().shl(32) or (height.toRawBits().toLong() and 0xffffffffL)
    }

    override fun close() {
        requireMainThread()
        val oldHandle = handle
        if (oldHandle == 0L) return
        for (holder in activeNativeSurfaces.values.toList()) {
            holder.destroySurface()
        }
        activeNativeSurfaces.clear()
        handle = 0
        if (animationFrameScheduled) {
            animationFrameScheduled = false
            Choreographer.getInstance().removeFrameCallback(animationFrameCallback)
        }
        mainHandler.removeCallbacksAndMessages(null)
        asyncRenderPending.set(false)
        hostContext = null
        textMetrics = null
        nativeDestroy(oldHandle)
        nodeCache.clear()
        childOrderCache.clear()
        assembledCache.clear()
        rootOrder = emptyList()
        sessionGeneration = -1L
        controls = emptyList()
    }

    private fun requireMainThread() {
        check(Looper.myLooper() == Looper.getMainLooper()) { "SwiftUIComposeHost requires the UI thread" }
    }

    private data class TextMetrics(val measurer: TextMeasurer, val density: Density)

    private data class ControlFont(val size: Double, val family: String, val weight: Int) {
        companion object {
            private val customFontFamilyCache = HashMap<Pair<String, Int>, FontFamily>()
            private const val MAX_FONT_FAMILY_CACHE = 128

            private fun cachedCustomFontFamily(family: String, fontWeight: Int): FontFamily {
                val cacheKey = Pair(family, fontWeight)
                synchronized(customFontFamilyCache) {
                    customFontFamilyCache[cacheKey]?.let { return it }
                }
                val face = if (Build.VERSION.SDK_INT >= 28) {
                    Typeface.create(Typeface.create(family, Typeface.NORMAL), fontWeight, false)
                } else {
                    Typeface.create(family, if (fontWeight >= 600) Typeface.BOLD else Typeface.NORMAL)
                }
                val resolved = FontFamily(face)
                synchronized(customFontFamilyCache) {
                    if (customFontFamilyCache.size >= MAX_FONT_FAMILY_CACHE) {
                        customFontFamilyCache.clear()
                    }
                    customFontFamilyCache[cacheKey] = resolved
                }
                return resolved
            }
        }

        fun style(): TextStyle {
            val fontWeight = weight.coerceIn(1, 1000)
            val fontFamily = when (family) {
                "Segoe UI", "sans-serif" -> FontFamily.SansSerif
                "Consolas", "monospace" -> FontFamily.Monospace
                "Georgia", "serif" -> FontFamily.Serif
                else -> cachedCustomFontFamily(family, fontWeight)
            }
            return TextStyle(fontSize = size.sp, fontFamily = fontFamily, fontWeight = FontWeight(fontWeight))
        }
    }

    private fun glassSources(nodes: List<Control>): Map<Int, Int> {
        val painted = mutableListOf<Int>()
        val sources = mutableMapOf<Int, Int>()
        nodes.forEachIndexed { index, node ->
            if (node.glass == null && (node.kind == "gradient" || node.kind == "image" ||
                    (node.kind == "shape" && (node.background?.alpha ?: 0f) > 0f))) {
                painted.add(index)
            } else if (node.glass != null || node.kind in glassControls) {
                painted.lastOrNull { i ->
                    val base = nodes[i]
                    base.x < node.x + node.width && base.y < node.y + node.height &&
                        base.x + base.width > node.x && base.y + base.height > node.y
                }?.let { sources[index] = it }
            }
        }
        return sources
    }

    private data class Control(
        val key: String,
        val id: Long,
        val kind: String,
        val button: Boolean,
        val text: String,
        val placeholder: String?,
        val secure: Boolean,
        val multiline: Boolean,
        val keyboardType: String?,
        val autocapitalization: String?,
        val submitLabel: String?,
        val boundFocus: Boolean?,
        val plainTextField: Boolean,
        val dark: Boolean?,
        val imagePath: String?,
        val vectorBounds: DoubleArray?,
        val vectorLayers: List<VectorLayerData>?,
        val x: Double,
        val y: Double,
        val width: Double,
        val height: Double,
        val font: ControlFont,
        val alignment: TextAlign,
        val lineSpacing: Double,
        val lineLimit: Int?,
        val enabled: Boolean,
        val opacity: Float,
        val blurRadius: Float,
        val backdropBlurRadius: Float,
        val glass: GlassRegion?,
        val rotation: Double,
        val scaleX: Double,
        val scaleY: Double,
        val clipCommands: DoubleArray?,
        val shadowColor: Color?,
        val shadowRadius: Double,
        val shadowX: Double,
        val shadowY: Double,
        val color: Color,
        val background: Color?,
        val borderColor: Color?,
        val borderWidth: Double,
        val cornerRadius: Double,
        val accessibilityLabel: String,
        val accessibilityHidden: Boolean,
        val magnifiable: Boolean,
        val scrollVertical: Boolean,
        val scrollHorizontal: Boolean,
        val scrollOffsetX: Double,
        val scrollOffsetY: Double,
        val scrollDismissesKeyboard: String?,
        val contentWidth: Double,
        val contentHeight: Double,
        val children: List<Control>,
        val gradientKind: String?,
        val gradientColors: List<Color>,
        val gradientStops: List<Double>,
        val gradientStartX: Double,
        val gradientStartY: Double,
        val gradientEndX: Double,
        val gradientEndY: Double,
        val boolValue: Boolean,
        val doubleValue: Double,
        val minValue: Double,
        val maxValue: Double,
        val stepValue: Double,
        val intValue: Int,
        val items: List<String>,
        val itemIcons: List<String>,
        val itemIconVectors: List<VectorIconData?>,
        val title: String?,
        val subtitle: String?,
        val styleName: String?,
        val tint: Color?,
        val isIndeterminate: Boolean,
        val alertActions: List<AlertActionItem>,
    ) {
        constructor(node: JSONObject, key: String? = null) : this(
            key = key ?: "${if (node.has("kind")) node.getString("kind") else if (node.optBoolean("button", false)) "button" else "text"}_${node.getLong("id")}",
            id = node.getLong("id"),
            kind = if (node.has("kind")) node.getString("kind") else if (node.getBoolean("button")) "button" else "text",
            button = node.optBoolean("button", node.optString("kind", "") == "button"),
            text = node.optString("text", ""),
            placeholder = if (node.has("placeholder") && !node.isNull("placeholder")) node.getString("placeholder") else null,
            secure = node.optBoolean("secure", false),
            multiline = node.optBoolean("multiline", false),
            keyboardType = if (node.has("keyboardType") && !node.isNull("keyboardType")) node.getString("keyboardType") else null,
            submitLabel = if (node.isNull("submitLabel")) null else node.getString("submitLabel"),
            boundFocus = if (node.isNull("boundFocus")) null else node.getBoolean("boundFocus"),
            autocapitalization = if (node.has("autocapitalization") && !node.isNull("autocapitalization")) node.getString("autocapitalization") else null,
            plainTextField = node.optBoolean("plainTextField", false),
            dark = if (node.has("dark") && !node.isNull("dark")) node.getBoolean("dark") else null,
            imagePath = if (node.has("imagePath") && !node.isNull("imagePath")) node.getString("imagePath") else null,
            vectorBounds = node.optJSONArray("vectorBounds")?.let { arr ->
                DoubleArray(arr.length()) { arr.getDouble(it) }
            },
            vectorLayers = node.optJSONArray("vectorLayers")?.let { arr ->
                List(arr.length()) { idx ->
                    val obj = arr.getJSONObject(idx)
                    val cmdsArr = obj.getJSONArray("commands")
                    VectorLayerData(
                        commands = DoubleArray(cmdsArr.length()) { cmdsArr.getDouble(it) },
                        fill = if (obj.has("fill") && !obj.isNull("fill")) Color(obj.getLong("fill").toInt()) else null,
                        stroke = if (obj.has("stroke") && !obj.isNull("stroke")) Color(obj.getLong("stroke").toInt()) else null,
                        strokeWidth = obj.optDouble("strokeWidth", 0.0),
                        dash = obj.optJSONArray("dash")?.let { arr -> DoubleArray(arr.length()) { arr.getDouble(it) } },
                    )
                }
            },
            x = node.optDouble("x", 0.0),
            y = node.optDouble("y", 0.0),
            width = node.optDouble("width", 0.0),
            height = node.optDouble("height", 0.0),
            font = ControlFont(
                node.optDouble("fontSize", 14.0),
                node.optString("fontFamily", "Segoe UI"),
                node.optInt("fontWeight", 400),
            ),
            alignment = when (node.optString("alignment", "leading")) {
                "center" -> TextAlign.Center
                "trailing" -> TextAlign.End
                else -> TextAlign.Start
            },
            lineSpacing = node.optDouble("lineSpacing", 0.0),
            lineLimit = if (node.has("lineLimit") && !node.isNull("lineLimit")) node.getInt("lineLimit") else null,
            enabled = node.optBoolean("enabled", true),
            opacity = node.optDouble("opacity", 1.0).toFloat().coerceIn(0f, 1f),
            blurRadius = node.optDouble("blurRadius", 0.0).toFloat().coerceAtLeast(0f),
            glass = GlassRegion.decode(node, key ?: node.getLong("id").toString()),
            backdropBlurRadius = node.optDouble("backdropBlurRadius", 0.0).toFloat().coerceAtLeast(0f),
            rotation = node.optDouble("rotation", 0.0),
            scaleX = node.optDouble("scaleX", 1.0),
            scaleY = node.optDouble("scaleY", 1.0),
            clipCommands = node.optJSONArray("clipCommands")?.let { arr ->
                DoubleArray(arr.length()) { arr.getDouble(it) }
            },
            shadowColor = if (node.has("shadowColor") && !node.isNull("shadowColor")) Color(node.getLong("shadowColor").toInt()) else null,
            shadowRadius = node.optDouble("shadowRadius", 0.0),
            shadowX = node.optDouble("shadowX", 0.0),
            shadowY = node.optDouble("shadowY", 0.0),
            color = if (node.has("foreground") && !node.isNull("foreground")) Color(node.getLong("foreground").toInt()) else Color.Unspecified,
            background = if (node.has("background") && !node.isNull("background")) Color(node.getLong("background").toInt()) else null,
            borderColor = if (node.has("borderColor") && !node.isNull("borderColor")) Color(node.getLong("borderColor").toInt()) else null,
            borderWidth = node.optDouble("borderWidth", 0.0),
            cornerRadius = node.optDouble("cornerRadius", 0.0),
            accessibilityLabel = node.optString("accessibilityLabel", ""),
            accessibilityHidden = node.optBoolean("accessibilityHidden", false),
            magnifiable = node.optBoolean("magnifiable", false),
            scrollVertical = node.optBoolean("scrollVertical", false),
            scrollHorizontal = node.optBoolean("scrollHorizontal", false),
            scrollOffsetX = node.optDouble("scrollOffsetX", 0.0),
            scrollOffsetY = node.optDouble("scrollOffsetY", 0.0),
            scrollDismissesKeyboard = if (node.has("scrollDismissesKeyboard") && !node.isNull("scrollDismissesKeyboard")) node.getString("scrollDismissesKeyboard") else null,
            contentWidth = node.optDouble("contentWidth", 0.0),
            contentHeight = node.optDouble("contentHeight", 0.0),
            children = node.optJSONArray("children")?.let { arr ->
                List(arr.length()) { Control(arr.getJSONObject(it)) }
            } ?: emptyList(),
            gradientKind = if (node.has("gradientKind") && !node.isNull("gradientKind")) node.getString("gradientKind") else null,
            gradientColors = node.optJSONArray("gradientColors")?.let { arr ->
                List(arr.length()) { Color(arr.getLong(it).toInt()) }
            } ?: emptyList(),
            gradientStops = node.optJSONArray("gradientStops")?.let { arr ->
                List(arr.length()) { arr.getDouble(it) }
            } ?: emptyList(),
            gradientStartX = node.optDouble("gradientStartX", 0.0),
            gradientStartY = node.optDouble("gradientStartY", 0.0),
            gradientEndX = node.optDouble("gradientEndX", 0.0),
            gradientEndY = node.optDouble("gradientEndY", 1.0),
            boolValue = node.optBoolean("boolValue", false),
            doubleValue = node.optDouble("doubleValue", 0.0),
            minValue = node.optDouble("minValue", 0.0),
            maxValue = node.optDouble("maxValue", 1.0),
            stepValue = node.optDouble("stepValue", 0.0),
            intValue = node.optInt("intValue", 0),
            items = node.optJSONArray("items")?.let { arr ->
                List(arr.length()) { arr.getString(it) }
            } ?: emptyList(),
            itemIcons = node.optJSONArray("itemIcons")?.let { arr ->
                List(arr.length()) { arr.getString(it) }
            } ?: emptyList(),
            itemIconVectors = node.optJSONArray("itemIconVectors")?.let { arr ->
                List(arr.length()) { idx ->
                    if (arr.isNull(idx)) {
                        null
                    } else {
                        val iconObj = arr.getJSONObject(idx)
                        val boundsArr = iconObj.optJSONArray("bounds")
                        val layersArr = iconObj.optJSONArray("layers")
                        if (boundsArr != null && boundsArr.length() == 4 && layersArr != null && layersArr.length() > 0) {
                            VectorIconData(
                                bounds = DoubleArray(4) { boundsArr.getDouble(it) },
                                layers = List(layersArr.length()) { lIdx ->
                                    val obj = layersArr.getJSONObject(lIdx)
                                    val cmdsArr = obj.getJSONArray("commands")
                                    VectorLayerData(
                                        commands = DoubleArray(cmdsArr.length()) { cmdsArr.getDouble(it) },
                                        fill = if (obj.has("fill") && !obj.isNull("fill")) Color(obj.getLong("fill").toInt()) else null,
                                        stroke = if (obj.has("stroke") && !obj.isNull("stroke")) Color(obj.getLong("stroke").toInt()) else null,
                                        strokeWidth = obj.optDouble("strokeWidth", 0.0),
                                        dash = obj.optJSONArray("dash")?.let { dArr -> DoubleArray(dArr.length()) { dArr.getDouble(it) } },
                                    )
                                },
                            )
                        } else null
                    }
                }
            } ?: emptyList(),
            title = if (node.has("title") && !node.isNull("title")) node.getString("title") else null,
            subtitle = if (node.has("subtitle") && !node.isNull("subtitle")) node.getString("subtitle") else null,
            styleName = if (node.has("styleName") && !node.isNull("styleName")) node.getString("styleName") else null,
            tint = if (node.has("tint") && !node.isNull("tint")) Color(node.getLong("tint").toInt()) else null,
            isIndeterminate = node.optBoolean("isIndeterminate", false),
            alertActions = node.optJSONArray("alertActions")?.let { arr ->
                List(arr.length()) { idx ->
                    val obj = arr.getJSONObject(idx)
                    AlertActionItem(
                        title = obj.getString("title"),
                        role = obj.optString("role", "default"),
                        enabled = obj.optBoolean("enabled", true),
                        actionId = obj.optLong("actionId", 0L),
                    )
                }
            } ?: emptyList(),
        )
    }

    private external fun nativeResize(
        handle: Long, width: Double, height: Double, invalidateMeasurements: Boolean,
    ): String?
    private external fun nativePress(handle: Long, id: Long, pressed: Boolean): String?
    private external fun nativeTap(handle: Long, id: Long): String?
    private external fun nativeTextInput(handle: Long, id: Long, text: String): String?
    private external fun nativeBoolInput(handle: Long, id: Long, value: Boolean): String?
    private external fun nativeDoubleInput(handle: Long, id: Long, value: Double, ended: Boolean): String?
    private external fun nativeIntInput(handle: Long, id: Long, value: Int): String?
    private external fun nativeStepInput(handle: Long, id: Long, delta: Int): String?
    private external fun nativeBack(handle: Long, id: Long): String?
    private external fun nativeDrag(handle: Long, id: Long, phase: Int, x: Double, y: Double): String?
    private external fun nativeMagnify(
        handle: Long, id: Long, phase: Int, magnification: Double, velocity: Double, centerX: Double, centerY: Double,
    ): String?
    private external fun nativeDismissPresentation(handle: Long): String?
    private external fun nativeFlushRender(handle: Long): String?
    private external fun nativeRequestFullSync(handle: Long): String?
    private external fun nativeTickAnimation(handle: Long): String?
    private external fun nativeSetColorScheme(handle: Long, isDark: Boolean): String?
    private external fun nativeSetSafeAreaInsets(
        handle: Long, top: Double, leading: Double, bottom: Double, trailing: Double,
    ): String?
    private external fun nativeSurfaceCreated(
        handle: Long, token: Int, surface: Surface, width: Double, height: Double, scale: Double,
    )
    private external fun nativeSurfaceChanged(
        handle: Long, token: Int, width: Double, height: Double, scale: Double,
    )
    private external fun nativeSurfaceDestroyed(handle: Long, token: Int)
    private external fun nativeSurfaceFrame(handle: Long, token: Int): Int
    private external fun nativeFocus(handle: Long, id: Long, focused: Boolean): String?
    private external fun nativeKeyboardHeightChanged(
        handle: Long, heightDp: Double, viewportWidthDp: Double, viewportHeightDp: Double,
    ): String?
    private external fun nativeSubmit(handle: Long, id: Long): String?
    private external fun nativeImageBytes(handle: Long, path: String): ByteArray?
    private external fun nativeDestroy(handle: Long)
}

/** Child order and its reverse edges have the same lifetime as the host snapshot. */
internal class ControlChildOrders {
    private val children = HashMap<String, List<String>>()
    private val parent = HashMap<String, String>()
    // Shared keys are unusual. Avoid allocating a set for every single-owner child.
    private val otherParents = HashMap<String, MutableSet<String>>()

    operator fun get(key: String): List<String>? = children[key]

    operator fun set(key: String, order: List<String>) {
        if (children[key] == order) return
        remove(key)
        if (order.isEmpty()) return
        children[key] = order
        for (child in order) {
            val current = parent[child]
            if (current == null) parent[child] = key
            else if (current != key) otherParents.getOrPut(child) { HashSet() }.add(key)
        }
    }

    fun remove(key: String) {
        // Only remove outgoing edges. Incoming edges must still invalidate
        // cached parents if a child is removed without an explicit order change.
        for (child in children.remove(key) ?: return) {
            if (parent[child] == key) parent.remove(child)
            otherParents[child]?.let {
                it.remove(key)
                if (it.isEmpty()) otherParents.remove(child)
            }
        }
    }

    fun invalidateAncestors(dirtyKeys: MutableSet<String>, assembled: MutableMap<String, *>) {
        if (dirtyKeys.isEmpty() || children.isEmpty()) return
        val pending = ArrayDeque(dirtyKeys)
        fun visit(key: String) {
            if (dirtyKeys.add(key)) {
                assembled.remove(key)
                pending.addLast(key)
            }
        }
        while (pending.isNotEmpty()) {
            val child = pending.removeFirst()
            parent[child]?.let { visit(it) }
            otherParents[child]?.forEach { visit(it) }
        }
    }

    fun clear() {
        children.clear()
        parent.clear()
        otherParents.clear()
    }
}

internal data class VectorLayerData(
    val commands: DoubleArray,
    val fill: Color?,
    val stroke: Color?,
    val strokeWidth: Double,
    val dash: DoubleArray?,
)

internal data class VectorIconData(
    val bounds: DoubleArray,
    val layers: List<VectorLayerData>,
)

internal fun appendComposePath(path: Path, commands: DoubleArray, scale: Float, tx: Float, ty: Float) {
    var i = 0
    while (i < commands.size) {
        when (commands[i].toInt()) {
            0 -> {
                if (i + 2 < commands.size) {
                    path.moveTo(commands[i + 1].toFloat() * scale + tx, commands[i + 2].toFloat() * scale + ty)
                }
                i += 3
            }
            1 -> {
                if (i + 2 < commands.size) {
                    path.lineTo(commands[i + 1].toFloat() * scale + tx, commands[i + 2].toFloat() * scale + ty)
                }
                i += 3
            }
            2 -> {
                if (i + 6 < commands.size) {
                    path.cubicTo(
                        commands[i + 1].toFloat() * scale + tx, commands[i + 2].toFloat() * scale + ty,
                        commands[i + 3].toFloat() * scale + tx, commands[i + 4].toFloat() * scale + ty,
                        commands[i + 5].toFloat() * scale + tx, commands[i + 6].toFloat() * scale + ty,
                    )
                }
                i += 7
            }
            3 -> {
                path.close()
                i += 1
            }
            else -> i += 1
        }
    }
}

internal fun buildComposePath(commands: DoubleArray, scale: Float, tx: Float, ty: Float): Path {
    val path = Path()
    appendComposePath(path, commands, scale, tx, ty)
    return path
}
