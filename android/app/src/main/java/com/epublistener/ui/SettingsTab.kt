package com.epublistener.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.epublistener.LibraryViewModel
import com.epublistener.UiState
import uniffi.epub_core.AppearanceMode
import uniffi.epub_core.TtsEngineMode

private data class EngineChoice(
    val mode: TtsEngineMode,
    val title: String,
    val subtitle: String,
    val icon: ImageVector,
)

private data class AppearanceChoice(
    val mode: AppearanceMode,
    val title: String,
)

@Composable
fun SettingsTab(state: UiState, palette: AppPalette, vm: LibraryViewModel) {
    val cfg = state.settings ?: return
    val engines = listOf(
        EngineChoice(TtsEngineMode.OFFLINE_KOKORO, "Kokoro", "离线朗读", Icons.Rounded.GraphicEq),
        EngineChoice(TtsEngineMode.SYSTEM, "系统语音", "无需下载", Icons.Rounded.RecordVoiceOver),
        EngineChoice(TtsEngineMode.ONLINE_API, "在线语音", "联网合成", Icons.Rounded.Cloud),
    )
    val appearances = listOf(
        AppearanceChoice(AppearanceMode.SYSTEM, "跟随系统"),
        AppearanceChoice(AppearanceMode.LIGHT, "浅色"),
        AppearanceChoice(AppearanceMode.DARK, "深色"),
    )

    LazyColumn(
        modifier = Modifier.fillMaxSize().padding(horizontal = 16.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
        contentPadding = PaddingValues(vertical = 12.dp),
    ) {
        // 朗读引擎分组
        item {
            SettingsGroup(title = "朗读引擎", palette = palette) {
                engines.forEachIndexed { idx, option ->
                    val selected = cfg.tts.mode == option.mode
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { vm.updateSettings { it.copy(tts = it.tts.copy(mode = option.mode)) } }
                            .padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(
                            option.icon,
                            contentDescription = null,
                            tint = if (selected) palette.accent else palette.inkMuted,
                            modifier = Modifier.size(19.dp),
                        )
                        Spacer(Modifier.width(12.dp))
                        Column(modifier = Modifier.weight(1f)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(
                                    option.title,
                                    fontSize = 15.sp,
                                    color = palette.ink,
                                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                )
                                if (selected) {
                                    Spacer(Modifier.width(6.dp))
                                    Surface(
                                        color = palette.accent.copy(alpha = 0.09f),
                                        shape = RoundedCornerShape(999.dp),
                                    ) {
                                        Row(
                                            modifier = Modifier.padding(horizontal = 6.dp, vertical = 2.dp),
                                            verticalAlignment = Alignment.CenterVertically,
                                        ) {
                                            Surface(color = palette.ready, shape = CircleShape, modifier = Modifier.size(5.dp)) {}
                                            Spacer(Modifier.width(4.dp))
                                            Text("已就绪", fontSize = 10.sp, color = palette.inkMuted, fontWeight = FontWeight.Medium)
                                        }
                                    }
                                }
                            }
                            Text(
                                option.subtitle,
                                fontSize = 12.sp,
                                color = palette.inkMuted,
                            )
                        }
                        if (selected) {
                            Icon(Icons.Rounded.Check, contentDescription = null, tint = palette.accent, modifier = Modifier.size(18.dp))
                        }
                    }
                    if (idx < engines.lastIndex) {
                        HorizontalDivider(modifier = Modifier.padding(start = 45.dp), color = palette.border)
                    }
                }
            }
        }

        // 音色分组（Kokoro 模式，右上角内嵌试听）
        val activeVoices = if (cfg.tts.mode == TtsEngineMode.OFFLINE_KOKORO) state.curatedVoices else emptyList()
        if (activeVoices.isNotEmpty()) {
            item {
                SettingsGroup(
                    title = "音色",
                    palette = palette,
                    trailingHeader = {
                        PreviewVoicePill(isSynthesizing = state.isSynthesizing, palette = palette, onClick = vm::testVoice)
                    },
                ) {
                    activeVoices.forEachIndexed { idx, voice ->
                        val selected = cfg.tts.kokoroVoice == voice
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable { vm.updateSettings { it.copy(tts = it.tts.copy(kokoroVoice = voice)) } }
                                .padding(horizontal = 14.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                voiceDisplayName(voice),
                                fontSize = 14.sp,
                                color = palette.ink,
                                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                modifier = Modifier.weight(1f),
                            )
                            if (selected) {
                                Icon(Icons.Rounded.Check, contentDescription = null, tint = palette.accent, modifier = Modifier.size(18.dp))
                            }
                        }
                        if (idx < activeVoices.lastIndex) {
                            HorizontalDivider(color = palette.border)
                        }
                    }
                }
            }
        } else {
            item {
                Surface(
                    color = palette.card,
                    shape = RoundedCornerShape(14.dp),
                    border = BorderStroke(0.5.dp, palette.border),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            state.statusBanner ?: "试听当前语音",
                            fontSize = 14.sp,
                            color = palette.inkMuted,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                        PreviewVoicePill(isSynthesizing = state.isSynthesizing, palette = palette, onClick = vm::testVoice)
                    }
                }
            }
        }

        // 阅读排版分组（带实时字号预览）
        item {
            SettingsGroup(title = "阅读排版", palette = palette) {
                Column(modifier = Modifier.padding(horizontal = 14.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Surface(
                        color = palette.bg,
                        shape = RoundedCornerShape(10.dp),
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Text(
                            "静下来听一本书，时间会走得慢一些。微风吹过山谷，带来松针的清香。",
                            fontSize = cfg.fontSize.sp,
                            lineHeight = (cfg.fontSize * 1.55f).sp,
                            color = palette.ink,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 10.dp),
                        )
                    }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text("正文字号", fontSize = 14.sp, color = palette.ink, modifier = Modifier.weight(1f))
                        Text("${cfg.fontSize.toInt()} pt", fontSize = 12.sp, color = palette.inkMuted)
                    }
                    Slider(
                        value = cfg.fontSize,
                        onValueChange = { v -> vm.updateSettings { it.copy(fontSize = v) } },
                        valueRange = 14f..26f,
                        steps = 11,
                        colors = SliderDefaults.colors(
                            thumbColor = palette.accent,
                            activeTrackColor = palette.accent,
                            inactiveTrackColor = palette.ink.copy(alpha = 0.14f),
                        ),
                    )
                }
                HorizontalDivider(color = palette.border)
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("整篇阅读视图", fontSize = 15.sp, color = palette.ink, modifier = Modifier.weight(1f))
                    Switch(
                        checked = cfg.readerMode,
                        onCheckedChange = { checked -> vm.updateSettings { it.copy(readerMode = checked) } },
                        colors = SwitchDefaults.colors(
                            checkedThumbColor = Color.White,
                            checkedTrackColor = palette.ready,
                        ),
                    )
                }
            }
        }

        // 外观分组（横向三联迷你缩略卡）
        item {
            SettingsGroup(title = "外观", palette = palette) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 12.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    appearances.forEach { option ->
                        val selected = cfg.appearance == option.mode
                        AppearanceThumbnailCard(
                            mode = option.mode,
                            title = option.title,
                            selected = selected,
                            palette = palette,
                            modifier = Modifier.weight(1f),
                            onClick = { vm.updateSettings { it.copy(appearance = option.mode) } },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun PreviewVoicePill(
    isSynthesizing: Boolean,
    palette: AppPalette,
    onClick: () -> Unit,
) {
    Surface(
        color = palette.accent.copy(alpha = 0.10f),
        shape = RoundedCornerShape(999.dp),
        modifier = Modifier
            .clip(RoundedCornerShape(999.dp))
            .clickable(enabled = !isSynthesizing, onClick = onClick),
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (isSynthesizing) {
                CircularProgressIndicator(color = palette.accent, modifier = Modifier.size(11.dp), strokeWidth = 1.8.dp)
                Spacer(Modifier.width(4.dp))
                Text("合成中", fontSize = 12.sp, color = palette.accent, fontWeight = FontWeight.SemiBold)
            } else {
                Icon(Icons.Rounded.PlayArrow, contentDescription = null, tint = palette.accent, modifier = Modifier.size(14.dp))
                Spacer(Modifier.width(2.dp))
                Text("试听", fontSize = 12.sp, color = palette.accent, fontWeight = FontWeight.SemiBold)
            }
        }
    }
}

@Composable
private fun AppearanceThumbnailCard(
    mode: AppearanceMode,
    title: String,
    selected: Boolean,
    palette: AppPalette,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(10.dp))
            .clickable(onClick = onClick),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Surface(
            shape = RoundedCornerShape(10.dp),
            border = BorderStroke(if (selected) 2.dp else 1.dp, if (selected) palette.accent else palette.border),
            modifier = Modifier.fillMaxWidth().height(64.dp),
        ) {
            when (mode) {
                AppearanceMode.LIGHT -> MiniThemePreviewHalf(isDark = false, modifier = Modifier.fillMaxSize())
                AppearanceMode.DARK -> MiniThemePreviewHalf(isDark = true, modifier = Modifier.fillMaxSize())
                AppearanceMode.SYSTEM -> Row(modifier = Modifier.fillMaxSize()) {
                    MiniThemePreviewHalf(isDark = false, modifier = Modifier.weight(1f).fillMaxHeight())
                    MiniThemePreviewHalf(isDark = true, modifier = Modifier.weight(1f).fillMaxHeight())
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
            if (selected) {
                Icon(Icons.Rounded.CheckCircle, contentDescription = null, tint = palette.accent, modifier = Modifier.size(13.dp))
            }
            Text(
                title,
                fontSize = 12.sp,
                fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                color = if (selected) palette.ink else palette.inkMuted,
                maxLines = 1,
            )
        }
    }
}

@Composable
private fun MiniThemePreviewHalf(isDark: Boolean, modifier: Modifier = Modifier) {
    val bg = if (isDark) Color(0xFF131314) else Color(0xFFF2F2F7)
    val card = if (isDark) Color(0xFF242527) else Color(0xFFFFFFFF)
    val line = if (isDark) Color(0xFFF5F5F7) else Color(0xFF1C1C1E)
    Surface(color = bg, modifier = modifier) {
        Column(modifier = Modifier.padding(6.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
            Surface(color = line.copy(alpha = 0.72f), shape = RoundedCornerShape(2.dp), modifier = Modifier.width(18.dp).height(4.dp)) {}
            Surface(color = card, shape = RoundedCornerShape(5.dp), modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.padding(5.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Surface(color = line.copy(alpha = 0.55f), shape = RoundedCornerShape(1.5.dp), modifier = Modifier.fillMaxWidth().height(3.dp)) {}
                    Surface(color = line.copy(alpha = 0.25f), shape = RoundedCornerShape(1.5.dp), modifier = Modifier.fillMaxWidth(0.65f).height(3.dp)) {}
                }
            }
        }
    }
}

@Composable
private fun SettingsGroup(
    title: String,
    palette: AppPalette,
    trailingHeader: (@Composable () -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                title,
                fontSize = 13.sp,
                fontWeight = FontWeight.Medium,
                color = palette.inkMuted,
                modifier = Modifier.weight(1f),
            )
            trailingHeader?.invoke()
        }
        Surface(
            color = palette.card,
            shape = RoundedCornerShape(14.dp),
            border = BorderStroke(0.5.dp, palette.border),
            modifier = Modifier.fillMaxWidth(),
        ) {
            Column(content = content)
        }
    }
}
