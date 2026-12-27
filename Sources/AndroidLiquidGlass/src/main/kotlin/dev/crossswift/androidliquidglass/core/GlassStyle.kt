package dev.crossswift.androidliquidglass.core

import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape

/** The base color fills only transparent pixels in the sampled page. */
data class GlassStyle(
    val dark: Boolean,
    val baseColor: Color = if (dark) Color.Black else Color(0xFFF2F2F7),
    val shape: Shape = CircleShape,
)
