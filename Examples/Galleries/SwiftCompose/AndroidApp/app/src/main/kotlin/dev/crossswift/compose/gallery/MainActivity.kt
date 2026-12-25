package dev.crossswift.compose.gallery

import android.graphics.Color as AndroidColor
import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.view.WindowCompat
import dev.crossswiftui.compose.ComposeSchema
import dev.crossswiftui.compose.ComposeToolkitRoot
import dev.crossswiftui.compose.ComposeWireStore
import dev.crossswiftui.compose.SwiftComposeBridge

class MainActivity : ComponentActivity() {
    private var nativeHandle: Long = 0L
    private val store = ComposeWireStore()
    private var activeDarkTheme by mutableStateOf(false)

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.light(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.light(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT),
        )
        super.onCreate(savedInstanceState)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
            }
        } else {
            window.attributes = window.attributes.apply {
                layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
        }

        nativeHandle = nativeCreate()
        val swiftSchemaJson = SwiftComposeBridge.nativeSchemaJson(nativeHandle)
        val hostOk = store.validateHandshake(swiftSchemaJson)
        val swiftError = SwiftComposeBridge.nativeValidateHandshake(
            nativeHandle,
            ComposeSchema.hostSchemaJson(),
        )
        if (!hostOk || swiftError != null) {
            Log.e(TAG, "Schema handshake failed: hostOk=$hostOk swiftError=$swiftError")
        } else {
            Log.i(TAG, "Schema handshake passed: ${ComposeSchema.TOOLKIT_ID} v${ComposeSchema.SCHEMA_VERSION}")
            val initialBatch = SwiftComposeBridge.nativeRender(nativeHandle, true)
            store.applyBatchJson(initialBatch)
        }

        setContent {
            val isDark = activeDarkTheme
            LaunchedEffect(isDark) {
                val style = if (isDark) {
                    SystemBarStyle.dark(AndroidColor.TRANSPARENT)
                } else {
                    SystemBarStyle.light(AndroidColor.TRANSPARENT, AndroidColor.TRANSPARENT)
                }
                enableEdgeToEdge(statusBarStyle = style, navigationBarStyle = style)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    window.isNavigationBarContrastEnforced = false
                }
                WindowCompat.getInsetsController(window, window.decorView).apply {
                    isAppearanceLightStatusBars = !isDark
                    isAppearanceLightNavigationBars = !isDark
                }
            }

            ComposeToolkitRoot(
                store = store,
                onEventJson = { eventJson ->
                    if (nativeHandle != 0L && !store.terminated) {
                        val batchJson = SwiftComposeBridge.nativeDispatchEvent(nativeHandle, eventJson)
                        store.applyBatchJson(batchJson)
                    }
                },
                onThemeModeChange = { dark ->
                    if (activeDarkTheme != dark) {
                        activeDarkTheme = dark
                    }
                },
            )
        }
    }

    override fun onDestroy() {
        if (nativeHandle != 0L) {
            SwiftComposeBridge.nativeDestroy(nativeHandle)
            nativeHandle = 0L
        }
        super.onDestroy()
    }

    private external fun nativeCreate(): Long

    companion object {
        private const val TAG = "SwiftComposeGallery"

        init {
            System.loadLibrary("SwiftComposeGallery")
        }
    }
}
