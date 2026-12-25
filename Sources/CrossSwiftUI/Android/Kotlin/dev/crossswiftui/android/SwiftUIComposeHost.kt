package dev.crossswiftui.android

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
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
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
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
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
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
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
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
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

/// Node path prefix for images whose bytes live in SwiftUI's ImageFrameStore.
private const val MEM_IMAGE_PREFIX = "mem://"

/** Presents one Swift renderer inside a bounded Compose layout with dual Android/iOS styling. */
@Keep
class SwiftUIComposeHost(
    private var handle: Long,
    initialStyle: AndroidUIStyle = AndroidUIStyle.ANDROID_NATIVE,
    private val showStyleSwitcher: Boolean = false,
    private val onOpenURL: ((String) -> Unit)? = null,
) : AutoCloseable {
    private var controls by mutableStateOf(emptyList<Control>())
    private val nodeCache = HashMap<String, Control>()
    private val childOrderCache = ControlChildOrders()
    private val assembledCache = HashMap<String, Control>()
    private var rootOrder: List<String> = emptyList()
    private var sessionGeneration: Long = -1L
    private var isRequestingFullSync: Boolean = false
    var uiStyle by mutableStateOf(initialStyle)
        private set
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

    fun setUIStyle(style: AndroidUIStyle) {
        requireMainThread()
        uiStyle = style
    }

    fun toggleUIStyle() {
        requireMainThread()
        uiStyle = if (uiStyle == AndroidUIStyle.IOS) AndroidUIStyle.ANDROID_NATIVE else AndroidUIStyle.IOS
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
            "tabBar" -> EdgeBleed(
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
            "clip" -> if (frame.cornerRadius == 0.0) {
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

        val snapshot = controls
        val effectiveDark = themeDark ?: dark
        Box(modifier = modifier.fillMaxSize().clipToBounds().onSizeChanged { viewport = it }) {
            CompositionLocalProvider(LocalCrossSwiftDark provides effectiveDark) {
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
    ) {
        val density = metrics.density
        val bleeds = nodes.map { frame ->
            computeEdgeBleed(
                frame = frame,
                screenOriginX = screenOriginX + childOffsetX,
                screenOriginY = screenOriginY + childOffsetY,
                allowSafeAreaBleed = allowSafeAreaBleed,
            )
        }
        Layout(
            modifier = modifier,
            content = {
                nodes.forEachIndexed { index, control ->
                    val bleed = bleeds[index]
                    val childScreenX = screenOriginX + childOffsetX + control.x - bleed.left
                    val childScreenY = screenOriginY + childOffsetY + control.y - bleed.top
                    key(control.key) {
                        RenderControl(
                            control = control,
                            metrics = metrics,
                            bleed = bleed,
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
                    child.place(
                        ((frame.x + childOffsetX - bleed.left) * scale).roundToInt(),
                        ((frame.y + childOffsetY - bleed.top) * scale).roundToInt(),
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
        bleed: EdgeBleed = EdgeBleed(),
        screenOriginX: Double = 0.0,
        screenOriginY: Double = 0.0,
        allowSafeAreaBleed: Boolean = false,
    ) {
        var baseModifier: Modifier = Modifier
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
        baseModifier = baseModifier.alpha(control.opacity).semantics {
            if (control.accessibilityLabel.isNotEmpty()) contentDescription = control.accessibilityLabel
            if (control.accessibilityHidden) hideFromAccessibility()
        }
        val style = control.font.style()
        val currentUIStyle = uiStyle
        val resolvedDark = control.dark ?: LocalCrossSwiftDark.current

        CompositionLocalProvider(
            LocalCrossSwiftDark provides resolvedDark,
        ) {
        when (control.kind) {
            "scroll" -> {
                val vScroll = rememberScrollState()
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
                    val mappedBg = if (currentUIStyle == AndroidUIStyle.ANDROID_NATIVE &&
                        (control.background == Color(0xFFF2F2F7) || (resolvedDark && control.background == Color.Black))
                    ) {
                        MaterialTheme.colorScheme.background
                    } else {
                        control.background
                    }
                    scrollMod = scrollMod.background(mappedBg)
                }
                scrollMod = scrollMod.clipToBounds()
                // A disabled scroll container (e.g. a hidden hit-testing overlay)
                // must not keep scrollable pointer input above the live page.
                if (control.enabled) {
                    if (control.scrollVertical) {
                        scrollMod = scrollMod.verticalScroll(vScroll)
                    }
                    if (control.scrollHorizontal) {
                        scrollMod = scrollMod.horizontalScroll(hScroll)
                    }
                }
                val contentW = (control.contentWidth.coerceAtLeast(control.width) + bleed.left + bleed.right).dp
                val contentH = (control.contentHeight.coerceAtLeast(control.height) + bleed.top + bleed.bottom).dp
                Box(modifier = scrollMod) {
                    RenderNodeList(
                        nodes = control.children,
                        metrics = metrics,
                        modifier = Modifier.width(contentW).height(contentH),
                        childOffsetX = bleed.left,
                        childOffsetY = bleed.top,
                        allowSafeAreaBleed = false,
                    )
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

            "shape" -> {
                var fill = control.background ?: control.color.takeIf { it != Color.Unspecified }
                val stroke = control.borderColor
                val borderW = control.borderWidth
                val radiusDp = control.cornerRadius

                // In Android Native (Material 3) mode, map iOS grouped canvas & 26pt grouped cards to native M3 OutlinedCard / theme background.
                if (currentUIStyle == AndroidUIStyle.ANDROID_NATIVE && fill != null) {
                    val darkMode = control.dark ?: LocalCrossSwiftDark.current
                    val isIosLightCanvas = fill == Color(0xFFF2F2F7)
                    val isIosDarkListCanvas = darkMode &&
                        fill == Color.Black &&
                        radiusDp == 0.0 &&
                        control.width >= 300.0 &&
                        control.height >= 200.0
                    val isIosGroupedCard = (
                        fill == Color.White ||
                            fill == Color(0xFF1C1C1E) ||
                            fill == Color(0xFF1C1C1F)
                        ) && radiusDp >= 22.0
                    if (isIosGroupedCard) {
                        RenderMaterial3SectionCard(modifier = baseModifier)
                        return@CompositionLocalProvider
                    }
                    if (isIosLightCanvas || isIosDarkListCanvas) {
                        fill = MaterialTheme.colorScheme.background
                    }
                }

                val strokePx = with(metrics.density) { borderW.dp.toPx() }
                val radiusPx = with(metrics.density) { radiusDp.dp.toPx() }
                Canvas(modifier = baseModifier.fillMaxSize()) {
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
                RenderDualStyleDivider(uiStyle = currentUIStyle, modifier = baseModifier)
            }

            "checkbox" -> {
                RenderDualStyleCheckbox(
                    uiStyle = currentUIStyle,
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
                RenderDualStyleMenu(
                    uiStyle = currentUIStyle,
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
                val pageBg = if (currentUIStyle == AndroidUIStyle.IOS) {
                    if (darkNav) Color.Black else Color(0xFFF2F2F7)
                } else {
                    MaterialTheme.colorScheme.background
                }
                val navController = rememberNavController()
                val navBackStackEntry by navController.currentBackStackEntryAsState()
                val pageCache = remember { mutableStateMapOf<String, List<Control>>() }
                val depthStack = remember { mutableListOf("0") }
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
                        navController.navigate("detail/$pageKey") {
                            launchSingleTop = true
                        }
                    } else if (depth < depthStack.size - 1) {
                        while (depthStack.size - 1 > depth && depthStack.size > 1) {
                            depthStack.removeAt(depthStack.lastIndex)
                            navController.popBackStack()
                        }
                    } else if (pageKey != currentKey) {
                        depthStack[depthStack.lastIndex] = pageKey
                        navController.navigate("detail/$pageKey") {
                            popUpTo("detail/$currentKey") { inclusive = true }
                            launchSingleTop = true
                        }
                    }
                }

                NavHost(
                    navController = navController,
                    startDestination = "home",
                    modifier = baseModifier.fillMaxSize().background(pageBg),
                ) {
                    composable("home") {
                        val nodes = pageCache["0"] ?: emptyList()
                        Box(modifier = Modifier.fillMaxSize().background(pageBg)) {
                            RenderNodeList(
                                nodes = nodes,
                                metrics = metrics,
                                modifier = Modifier.fillMaxSize(),
                                screenOriginX = screenOriginX,
                                screenOriginY = screenOriginY,
                                childOffsetX = bleed.left,
                                childOffsetY = bleed.top,
                                allowSafeAreaBleed = allowSafeAreaBleed,
                            )
                        }
                    }
                    composable("detail/{key}") { backStackEntry ->
                        val key = backStackEntry.arguments?.getString("key") ?: "0"
                        val nodes = pageCache[key] ?: emptyList()
                        Box(modifier = Modifier.fillMaxSize().background(pageBg)) {
                            RenderNodeList(
                                nodes = nodes,
                                metrics = metrics,
                                modifier = Modifier.fillMaxSize(),
                                screenOriginX = screenOriginX,
                                screenOriginY = screenOriginY,
                                childOffsetX = bleed.left,
                                childOffsetY = bleed.top,
                                allowSafeAreaBleed = allowSafeAreaBleed,
                            )
                        }
                    }
                }
            }

            "listItem" -> {
                val hitNode = control.children.lastOrNull {
                    it.kind == "hitArea" && it.width >= control.width * 0.7
                }
                val bgShape = control.children.firstOrNull {
                    it.kind == "shape" &&
                        it.background != null &&
                        it.borderWidth == 0.0 &&
                        it.width >= control.width * 0.85 &&
                        it.height >= control.height * 0.75
                }
                val contentChildren = control.children.filter { it !== hitNode && it !== bgShape }
                val clickModifier = if (hitNode != null && hitNode.enabled) {
                    baseModifier
                        .fillMaxSize()
                        .clickable {
                            if (handle != 0L) update(nativeTap(handle, hitNode.id))
                        }
                } else {
                    baseModifier.fillMaxSize()
                }

                if (currentUIStyle == AndroidUIStyle.ANDROID_NATIVE) {
                    val rawBg = bgShape?.background
                    val isDefaultIosRowBg = rawBg == null ||
                        rawBg == Color.White ||
                        rawBg == Color(0xFF1C1C1E) ||
                        rawBg == Color(0xFF1C1C1F) ||
                        rawBg == MaterialTheme.colorScheme.surfaceContainerLow
                    val rowContainerColor = if (isDefaultIosRowBg) Color.Transparent else rawBg!!

                    val hasDisqualifyingKind = contentChildren.any {
                        it.kind == "scroll" || it.kind == "segmented" || it.kind == "slider" ||
                            it.kind == "textField" || it.kind == "searchField" ||
                            it.kind == "progressLinear" || it.kind == "navStack" ||
                            ((it.kind == "datePicker" || it.kind == "timePicker") && it.styleName == "graphical") ||
                            it.kind == "disclosureHeader" || it.kind == "hitArea" ||
                            it.kind == "button" || it.kind == "semanticButton"
                    }
                    val interactiveControls = contentChildren.filter {
                        it.kind == "switch" || it.kind == "checkbox" ||
                            it.kind == "stepper" || it.kind == "menu" ||
                            ((it.kind == "datePicker" || it.kind == "timePicker") && it.styleName != "graphical")
                    }
                    val textNodes = contentChildren.filter { it.kind == "text" }

                    val headlineNode = if (!hasDisqualifyingKind && interactiveControls.size <= 1 && textNodes.size in 1..3) {
                        textNodes
                            .filter { it.x <= control.width * 0.55 }
                            .minWithOrNull(compareBy<Control> { it.y }.thenBy { it.x })
                    } else null

                    val supportingNode = if (headlineNode != null) {
                        textNodes
                            .filter {
                                it !== headlineNode &&
                                    kotlin.math.abs(it.x - headlineNode.x) <= 14.0 &&
                                    it.y > headlineNode.y + 4.0
                            }
                            .minByOrNull { it.y }
                    } else null

                    val remainingTexts = if (headlineNode != null) {
                        textNodes.filter { it !== headlineNode && it !== supportingNode }
                    } else emptyList()

                    val trailingTextOk = remainingTexts.all {
                        it.x > (headlineNode?.x ?: 0.0) + 20.0
                    }

                    val leadingNodes = if (headlineNode != null && trailingTextOk) {
                        contentChildren.filter {
                            it !== headlineNode && it !== supportingNode &&
                                it !in interactiveControls && it !in remainingTexts &&
                                (it.x + it.width) <= headlineNode.x + 4.0
                        }
                    } else emptyList()

                    val trailingNodes = if (headlineNode != null && trailingTextOk) {
                        contentChildren.filter {
                            it !== headlineNode && it !== supportingNode &&
                                it !in leadingNodes &&
                                (
                                    it in interactiveControls ||
                                        it in remainingTexts ||
                                        (it.x >= control.width * 0.5 && it.x >= headlineNode.x + 16.0)
                                    )
                        }
                    } else emptyList()

                    val accountedCount = (if (headlineNode != null) 1 else 0) +
                        (if (supportingNode != null) 1 else 0) +
                        leadingNodes.size +
                        trailingNodes.size
                    val minListHeight = if (supportingNode != null) 56.0 else 38.0
                    val canUseMaterialListItem = headlineNode != null &&
                        trailingTextOk &&
                        accountedCount == contentChildren.size &&
                        control.height >= minListHeight

                    if (canUseMaterialListItem) {
                        val headline = headlineNode!!
                        val headlineColor = headline.color.takeIf { it != Color.Unspecified }
                            ?: MaterialTheme.colorScheme.onSurface
                        val headlineStyle = MaterialTheme.typography.bodyLarge.copy(
                            fontSize = headline.font.size.sp,
                            fontWeight = headline.font.style().fontWeight,
                        )
                        ListItem(
                            headlineContent = {
                                Text(
                                    text = headline.text,
                                    color = headlineColor,
                                    style = headlineStyle,
                                    maxLines = headline.lineLimit ?: 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            },
                            supportingContent = supportingNode?.let { sup ->
                                {
                                    val supColor = sup.color.takeIf { it != Color.Unspecified }
                                        ?: MaterialTheme.colorScheme.onSurfaceVariant
                                    Text(
                                        text = sup.text,
                                        color = supColor,
                                        style = MaterialTheme.typography.bodyMedium.copy(
                                            fontSize = sup.font.size.sp,
                                            fontWeight = sup.font.style().fontWeight,
                                        ),
                                        maxLines = sup.lineLimit ?: 2,
                                        overflow = TextOverflow.Ellipsis,
                                    )
                                }
                            },
                            leadingContent = if (leadingNodes.isNotEmpty()) {
                                {
                                    val minX = leadingNodes.minOf { it.x }
                                    val minY = leadingNodes.minOf { it.y }
                                    val maxX = leadingNodes.maxOf { it.x + it.width }
                                    val maxY = leadingNodes.maxOf { it.y + it.height }
                                    val shifted = leadingNodes.map { it.copy(x = it.x - minX, y = it.y - minY) }
                                    RenderNodeList(
                                        nodes = shifted,
                                        metrics = metrics,
                                        modifier = Modifier
                                            .width((maxX - minX).coerceAtLeast(1.0).dp)
                                            .height((maxY - minY).coerceAtLeast(1.0).dp),
                                    )
                                }
                            } else null,
                            trailingContent = if (trailingNodes.isNotEmpty()) {
                                {
                                    if (trailingNodes.size == 1 && trailingNodes.first().kind == "text") {
                                        val trailingText = trailingNodes.first()
                                        val trailingColor = trailingText.color.takeIf { it != Color.Unspecified }
                                            ?: MaterialTheme.colorScheme.onSurfaceVariant
                                        Text(
                                            text = trailingText.text,
                                            color = trailingColor,
                                            style = MaterialTheme.typography.bodyMedium.copy(
                                                fontSize = trailingText.font.size.sp,
                                                fontWeight = trailingText.font.style().fontWeight,
                                            ),
                                            maxLines = trailingText.lineLimit ?: 1,
                                            overflow = TextOverflow.Ellipsis,
                                        )
                                    } else {
                                        val minX = trailingNodes.minOf { it.x }
                                        val minY = trailingNodes.minOf { it.y }
                                        val maxX = trailingNodes.maxOf { it.x + it.width }
                                        val maxY = trailingNodes.maxOf { it.y + it.height }
                                        val shifted = trailingNodes.map { it.copy(x = it.x - minX, y = it.y - minY) }
                                        RenderNodeList(
                                            nodes = shifted,
                                            metrics = metrics,
                                            modifier = Modifier
                                                .width((maxX - minX).coerceAtLeast(1.0).dp)
                                                .height((maxY - minY).coerceAtLeast(1.0).dp),
                                        )
                                    }
                                }
                            } else null,
                            modifier = clickModifier,
                            colors = ListItemDefaults.colors(
                                containerColor = rowContainerColor,
                                headlineColor = MaterialTheme.colorScheme.onSurface,
                                supportingColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                leadingIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                                trailingIconColor = MaterialTheme.colorScheme.onSurfaceVariant,
                            ),
                        )
                    } else {
                        Surface(
                            modifier = clickModifier,
                            color = rowContainerColor,
                            contentColor = MaterialTheme.colorScheme.onSurface,
                        ) {
                            RenderNodeList(
                                nodes = contentChildren,
                                metrics = metrics,
                                modifier = Modifier.fillMaxSize(),
                            )
                        }
                    }
                } else {
                    Box(modifier = clickModifier) {
                        RenderNodeList(
                            nodes = if (hitNode != null) control.children.filter { it !== hitNode } else control.children,
                            metrics = metrics,
                            modifier = Modifier.fillMaxSize(),
                        )
                    }
                }
            }

            "sheet" -> {
                val sheetW = control.contentWidth.coerceAtLeast(280.0).dp
                val sheetH = control.contentHeight.coerceAtLeast(220.0).dp
                RenderDualStyleSheet(
                    uiStyle = currentUIStyle,
                    onDismiss = {
                        if (handle != 0L) update(nativeDismissPresentation(handle))
                    },
                ) {
                    RenderNodeList(
                        nodes = control.children,
                        metrics = metrics,
                        modifier = Modifier.width(sheetW).height(sheetH),
                    )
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
                val modifier = if (control.enabled) {
                    baseModifier.fillMaxSize().clickable {
                        if (handle != 0L) update(nativeTap(handle, control.id))
                    }
                } else {
                    baseModifier.fillMaxSize()
                }
                Box(modifier = modifier)
            }

            "dragArea" -> {
                val densityScale = metrics.density.density.toDouble()
                val originX = control.minValue
                val originY = control.maxValue
                val dragModifier = if (control.enabled) {
                    Modifier.pointerInput(control.id, originX, originY) {
                        awaitEachGesture {
                            val down = awaitFirstDown(requireUnconsumed = false)
                            var lastX = originX + down.position.x / densityScale
                            var lastY = originY + down.position.y / densityScale
                            if (handle != 0L) {
                                update(nativeDrag(handle, 0L, 2, lastX, lastY))
                            }
                            do {
                                val event = awaitPointerEvent()
                                val change = event.changes.firstOrNull { it.id == down.id } ?: event.changes.firstOrNull()
                                if (change != null) {
                                    lastX = originX + change.position.x / densityScale
                                    lastY = originY + change.position.y / densityScale
                                    if (change.pressed) {
                                        if ((change.position - down.position).getDistance() > 2f) {
                                            change.consume()
                                        }
                                        if (handle != 0L) {
                                            update(nativeDrag(handle, 0L, 1, lastX, lastY))
                                        }
                                    }
                                }
                            } while (event.changes.any { it.pressed })
                            if (handle != 0L) {
                                update(nativeDrag(handle, 0L, 3, lastX, lastY))
                            }
                        }
                    }
                } else {
                    Modifier
                }
                Box(modifier = baseModifier.fillMaxSize().then(dragModifier))
            }

            "switch" -> {
                RenderDualStyleSwitch(
                    uiStyle = currentUIStyle,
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
                RenderDualStyleSlider(
                    uiStyle = currentUIStyle,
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
                RenderDualStyleSegmentedControl(
                    uiStyle = currentUIStyle,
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

            "stepper" -> {
                RenderDualStyleStepper(
                    uiStyle = currentUIStyle,
                    enabled = control.enabled,
                    tint = control.tint,
                    modifier = baseModifier,
                    onStep = { delta ->
                        if (handle != 0L) update(nativeStepInput(handle, control.id, delta))
                    },
                )
            }

            "searchField" -> {
                RenderDualStyleSearchBar(
                    uiStyle = currentUIStyle,
                    dark = control.dark ?: LocalCrossSwiftDark.current,
                    text = control.text,
                    placeholder = control.placeholder ?: control.title,
                    enabled = control.enabled,
                    modifier = baseModifier,
                    onValueChange = { newText ->
                        if (handle != 0L) update(nativeTextInput(handle, control.id, newText))
                    },
                    onSubmit = {
                        if (handle != 0L) update(nativeSubmit(handle, control.id))
                    },
                )
            }

            "datePicker", "timePicker" -> {
                val components = control.subtitle ?: if (control.kind == "timePicker") "hourAndMinute" else "dateAndTime"
                val hasBounds = control.maxValue > control.minValue && control.maxValue > 1000.0
                RenderDualStyleDatePicker(
                    uiStyle = currentUIStyle,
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
                RenderDualStyleConfirmationDialog(
                    uiStyle = currentUIStyle,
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
                RenderDualStylePopover(
                    uiStyle = currentUIStyle,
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
                val labelNodes = control.children
                val shiftedLabels = if (currentUIStyle == AndroidUIStyle.ANDROID_NATIVE && labelNodes.isNotEmpty()) {
                    val shiftX = labelNodes.minOf { it.x }.coerceAtLeast(0.0)
                    labelNodes.map { it.copy(x = (it.x - shiftX).coerceAtLeast(0.0)) }
                } else {
                    labelNodes
                }
                RenderDualStyleDisclosureHeader(
                    uiStyle = currentUIStyle,
                    expanded = control.boolValue,
                    enabled = control.enabled,
                    modifier = baseModifier,
                    onToggle = {
                        if (handle != 0L) update(nativeTap(handle, control.id))
                    },
                ) {
                    RenderNodeList(
                        nodes = shiftedLabels,
                        metrics = metrics,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }

            "progressLinear" -> {
                RenderDualStyleLinearProgress(
                    uiStyle = currentUIStyle,
                    progress = control.doubleValue,
                    tint = control.tint,
                    modifier = baseModifier,
                )
            }

            "progressCircular" -> {
                RenderDualStyleCircularProgress(
                    uiStyle = currentUIStyle,
                    tint = control.tint,
                    modifier = baseModifier,
                )
            }

            "navBar" -> {
                val actionsW = control.contentWidth
                val actionsH = control.contentHeight
                val hoistedActions = control.children
                val actionsSlot: (@Composable () -> Unit)? = if (hoistedActions.isNotEmpty() && actionsW > 0.0 && actionsH > 0.0) {
                    {
                        val m3PillBg = MaterialTheme.colorScheme.secondaryContainer
                        val m3PillBorder = MaterialTheme.colorScheme.outlineVariant
                        val m3PillFg = MaterialTheme.colorScheme.onSecondaryContainer
                        val styledActions = if (currentUIStyle == AndroidUIStyle.ANDROID_NATIVE) {
                            hoistedActions.map { child ->
                                when (child.kind) {
                                    "shape" -> {
                                        if (child.height >= 26.0 && child.cornerRadius in 4.0..10.0) {
                                            val hasVisibleBg = child.background != null && child.background.alpha > 0.01f
                                            val hasVisibleBorder = child.borderColor != null && child.borderColor.alpha > 0.01f && child.borderWidth > 0.0
                                            child.copy(
                                                background = if (hasVisibleBg) m3PillBg else child.background,
                                                borderColor = if (hasVisibleBorder) m3PillBorder else child.borderColor,
                                                cornerRadius = child.height / 2.0,
                                            )
                                        } else child
                                    }
                                    "text" -> child.copy(color = m3PillFg)
                                    "vector" -> child.copy(
                                        vectorLayers = child.vectorLayers?.map { layer ->
                                            layer.copy(
                                                fill = if (layer.fill != null) m3PillFg else null,
                                                stroke = if (layer.stroke != null) m3PillFg else null,
                                            )
                                        },
                                    )
                                    else -> child
                                }
                            }
                        } else {
                            hoistedActions
                        }
                        Box(
                            modifier = Modifier
                                .padding(end = 8.dp)
                                .width(actionsW.dp)
                                .height(actionsH.dp),
                        ) {
                            RenderNodeList(
                                nodes = styledActions,
                                metrics = metrics,
                                modifier = Modifier.fillMaxSize(),
                            )
                        }
                    }
                } else null

                RenderDualStyleNavigationBar(
                    uiStyle = currentUIStyle,
                    title = control.title ?: "",
                    backTitle = control.subtitle ?: "Back",
                    canGoBack = control.canGoBack,
                    topSystemBarInset = bleed.top.dp,
                    startSystemBarInset = bleed.left.dp,
                    endSystemBarInset = bleed.right.dp,
                    modifier = baseModifier,
                    onBack = {
                        if (handle != 0L) update(nativeBack(handle, control.id))
                    },
                    onToggleStyle = if (showStyleSwitcher) { { toggleUIStyle() } } else null,
                    actionsContent = actionsSlot,
                )
            }

            "tabBar" -> {
                RenderDualStyleTabBar(
                    uiStyle = currentUIStyle,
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
                        if (handle != 0L) update(nativeIntInput(handle, control.id, idx))
                    },
                )
            }

            "alert" -> {
                RenderDualStyleAlert(
                    uiStyle = currentUIStyle,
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
                RenderDualStyleTextField(
                    uiStyle = currentUIStyle,
                    dark = resolvedDark,
                    text = control.text,
                    placeholder = control.placeholder,
                    secure = control.secure,
                    multiline = control.multiline,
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
                RenderDualStyleButton(
                    uiStyle = currentUIStyle,
                    title = control.title ?: control.text,
                    styleName = control.styleName ?: "borderedProminent",
                    role = control.subtitle ?: "",
                    tint = control.tint,
                    textColorOverride = control.color,
                    textStyle = style,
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
            if (env.has("uiStyle") && !env.isNull("uiStyle")) {
                when (env.getString("uiStyle").lowercase()) {
                    "ios" -> uiStyle = AndroidUIStyle.IOS
                    "android", "material", "material3", "native" -> uiStyle = AndroidUIStyle.ANDROID_NATIVE
                }
            }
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

    private data class Control(
        val key: String,
        val id: Long,
        val kind: String,
        val button: Boolean,
        val text: String,
        val placeholder: String?,
        val secure: Boolean,
        val multiline: Boolean,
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
        val scrollVertical: Boolean,
        val scrollHorizontal: Boolean,
        val scrollOffsetX: Double,
        val scrollOffsetY: Double,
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
        val canGoBack: Boolean,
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
            scrollVertical = node.optBoolean("scrollVertical", false),
            scrollHorizontal = node.optBoolean("scrollHorizontal", false),
            scrollOffsetX = node.optDouble("scrollOffsetX", 0.0),
            scrollOffsetY = node.optDouble("scrollOffsetY", 0.0),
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
            canGoBack = node.optBoolean("canGoBack", false),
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
    private external fun nativeTap(handle: Long, id: Long): String?
    private external fun nativeTextInput(handle: Long, id: Long, text: String): String?
    private external fun nativeBoolInput(handle: Long, id: Long, value: Boolean): String?
    private external fun nativeDoubleInput(handle: Long, id: Long, value: Double, ended: Boolean): String?
    private external fun nativeIntInput(handle: Long, id: Long, value: Int): String?
    private external fun nativeStepInput(handle: Long, id: Long, delta: Int): String?
    private external fun nativeBack(handle: Long, id: Long): String?
    private external fun nativeDrag(handle: Long, id: Long, phase: Int, x: Double, y: Double): String?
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
