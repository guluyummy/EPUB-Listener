package com.epublistener.ui

import androidx.compose.ui.graphics.Color

data class AppPalette(
    val isDark: Boolean,
    val bg: Color,
    val card: Color,
    val accent: Color,
    val onAccent: Color,
    val ink: Color,
    val inkMuted: Color,
    val border: Color,
    val ready: Color,
)

val AppleLightPalette = AppPalette(
    isDark = false,
    bg = Color(0xFFF2F2F7),
    card = Color(0xFFFFFFFF),
    accent = Color(0xFF1C1C1E),
    onAccent = Color(0xFFFFFFFF),
    ink = Color(0xFF1C1C1E),
    inkMuted = Color(0xFF1C1C1E).copy(alpha = 0.56f),
    border = Color(0xFF1C1C1E).copy(alpha = 0.08f),
    ready = Color(0xFF34C759),
)

val AppleDarkGreyPalette = AppPalette(
    isDark = true,
    bg = Color(0xFF131314),
    card = Color(0xFF1E1F20),
    accent = Color(0xFFF5F5F7),
    onAccent = Color(0xFF131314),
    ink = Color(0xFFF5F5F7),
    inkMuted = Color(0xFF98989D),
    border = Color(0xFFFFFFFF).copy(alpha = 0.08f),
    ready = Color(0xFF30D158),
)

fun voiceDisplayName(id: String): String = when (id) {
    "zf_001" -> "中文女声 01"
    "zf_002" -> "中文女声 02"
    "zf_003" -> "中文女声 03"
    "zf_004" -> "中文女声 04"
    "zf_005" -> "中文女声 05"
    "zm_009" -> "中文男声 09"
    "zm_010" -> "中文男声 10"
    "zm_011" -> "中文男声 11"
    "af_maple" -> "英文女声 Maple"
    "af_sol" -> "英文女声 Sol"
    else -> id
}
