package dev.crossswift.compose

import android.app.Activity
import android.content.Context
import android.content.res.Configuration
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.ui.graphics.toArgb

object ComposeBridge {
    @JvmStatic
    private external fun nativeSetSystemTheme(handle: Long, dark: Boolean, lightColors: String?, darkColors: String?)

    fun updateSystemTheme(handle: Long, context: Context) {
        val mode = context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK
        val dark = mode == Configuration.UI_MODE_NIGHT_YES
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            nativeSetSystemTheme(
                handle, dark,
                dynamicLightColorScheme(context).encodeRoles(),
                dynamicDarkColorScheme(context).encodeRoles(),
            )
        } else {
            nativeSetSystemTheme(handle, dark, null, null)
        }
    }

    private fun ColorScheme.encodeRoles(): String = listOf(
        "primary=" + primary.toArgb().toUInt().toString(16),
        "onPrimary=" + onPrimary.toArgb().toUInt().toString(16),
        "primaryContainer=" + primaryContainer.toArgb().toUInt().toString(16),
        "onPrimaryContainer=" + onPrimaryContainer.toArgb().toUInt().toString(16),
        "secondary=" + secondary.toArgb().toUInt().toString(16),
        "onSecondary=" + onSecondary.toArgb().toUInt().toString(16),
        "secondaryContainer=" + secondaryContainer.toArgb().toUInt().toString(16),
        "onSecondaryContainer=" + onSecondaryContainer.toArgb().toUInt().toString(16),
        "tertiary=" + tertiary.toArgb().toUInt().toString(16),
        "onTertiary=" + onTertiary.toArgb().toUInt().toString(16),
        "tertiaryContainer=" + tertiaryContainer.toArgb().toUInt().toString(16),
        "onTertiaryContainer=" + onTertiaryContainer.toArgb().toUInt().toString(16),
        "error=" + error.toArgb().toUInt().toString(16),
        "onError=" + onError.toArgb().toUInt().toString(16),
        "errorContainer=" + errorContainer.toArgb().toUInt().toString(16),
        "onErrorContainer=" + onErrorContainer.toArgb().toUInt().toString(16),
        "surface=" + surface.toArgb().toUInt().toString(16),
        "onSurface=" + onSurface.toArgb().toUInt().toString(16),
        "onSurfaceVariant=" + onSurfaceVariant.toArgb().toUInt().toString(16),
        "surfaceContainerLowest=" + surfaceContainerLowest.toArgb().toUInt().toString(16),
        "surfaceContainerLow=" + surfaceContainerLow.toArgb().toUInt().toString(16),
        "surfaceContainer=" + surfaceContainer.toArgb().toUInt().toString(16),
        "surfaceContainerHigh=" + surfaceContainerHigh.toArgb().toUInt().toString(16),
        "surfaceContainerHighest=" + surfaceContainerHighest.toArgb().toUInt().toString(16),
        "surfaceVariant=" + surfaceVariant.toArgb().toUInt().toString(16),
        "outline=" + outline.toArgb().toUInt().toString(16),
        "outlineVariant=" + outlineVariant.toArgb().toUInt().toString(16),
    ).joinToString(",")

    @JvmStatic
    external fun nativeSchemaJson(handle: Long): String

    @JvmStatic
    external fun nativeValidateHandshake(handle: Long, hostSchemaJson: String): String?

    @JvmStatic
    external fun nativeSetRefreshCallback(handle: Long, callback: Runnable?)

    @JvmStatic
    external fun nativeSetDismissKeyboardCallback(handle: Long, callback: Runnable?)

    @JvmStatic
    external fun nativeOnKeyboardHeightChanged(
        handle: Long,
        heightDp: Double,
        viewportWidthDp: Double,
        viewportHeightDp: Double,
    ): String?

    /** Clears view focus and hides the soft keyboard via `WindowInsetsControllerCompat`. */
    fun hideSoftKeyboard(activity: Activity) {
        Handler(Looper.getMainLooper()).post {
            val window = activity.window ?: return@post
            val decorView = window.decorView
            decorView.findFocus()?.clearFocus()
            WindowCompat.getInsetsController(window, decorView)
                .hide(WindowInsetsCompat.Type.ime())
        }
    }

    /** Installs the default Android IME dismissal hook for a `SwiftCompose` session handle. */
    fun installDismissKeyboardHandler(handle: Long, activity: Activity) {
        nativeSetDismissKeyboardCallback(handle, Runnable { hideSoftKeyboard(activity) })
    }

    @JvmStatic
    external fun nativeRender(handle: Long, forceFull: Boolean): String

    @JvmStatic
    external fun nativeRenderIfNeeded(handle: Long): String?

    @JvmStatic
    external fun nativeDispatchEvent(handle: Long, eventJson: String): String

    @JvmStatic
    external fun nativeBeginNewSessionEpoch(handle: Long): String

    @JvmStatic
    external fun nativeDestroy(handle: Long)
}
