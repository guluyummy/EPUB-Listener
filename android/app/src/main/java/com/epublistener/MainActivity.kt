package com.epublistener

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.FormatListBulleted
import androidx.compose.material.icons.automirrored.rounded.MenuBook
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.viewmodel.compose.viewModel
import uniffi.epub_core.AppearanceMode
import uniffi.epub_core.TtsEngineMode

private data class AppPalette(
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

private val AppleLightPalette = AppPalette(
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

private val AppleDarkGreyPalette = AppPalette(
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

private fun voiceDisplayName(id: String): String = when (id) {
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
    "news-female" -> "播音女声"
    "news-female-2" -> "新闻女声"
    "leijun-1" -> "沉稳男声"
    else -> id
}

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            EpubListenerAppShell()
        }
    }
}

@Composable
private fun EpubListenerAppShell(vm: LibraryViewModel = viewModel()) {
    val state by vm.state.collectAsState()
    val systemDark = isSystemInDarkTheme()
    val isDark = when (state.settings?.appearance ?: AppearanceMode.SYSTEM) {
        AppearanceMode.SYSTEM -> systemDark
        AppearanceMode.LIGHT -> false
        AppearanceMode.DARK -> true
    }
    val palette = if (isDark) AppleDarkGreyPalette else AppleLightPalette

    val colorScheme = if (isDark) {
        darkColorScheme(
            primary = palette.accent,
            onPrimary = palette.onAccent,
            primaryContainer = palette.accent.copy(alpha = 0.16f),
            onPrimaryContainer = palette.accent,
            secondary = palette.accent,
            background = palette.bg,
            onBackground = palette.ink,
            surface = palette.bg,
            onSurface = palette.ink,
            surfaceContainer = palette.card,
            onSurfaceVariant = palette.inkMuted,
            outlineVariant = palette.border,
        )
    } else {
        lightColorScheme(
            primary = palette.accent,
            onPrimary = palette.onAccent,
            primaryContainer = palette.accent.copy(alpha = 0.12f),
            onPrimaryContainer = palette.accent,
            secondary = palette.accent,
            background = palette.bg,
            onBackground = palette.ink,
            surface = palette.bg,
            onSurface = palette.ink,
            surfaceContainer = palette.card,
            onSurfaceVariant = palette.inkMuted,
            outlineVariant = palette.border,
        )
    }

    MaterialTheme(colorScheme = colorScheme) {
        EpubListenerRoot(vm = vm, state = state, palette = palette)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun EpubListenerRoot(vm: LibraryViewModel, state: UiState, palette: AppPalette) {
    var tab by remember { mutableIntStateOf(0) }
    var showFullPlayer by remember { mutableStateOf(false) }
    var showChapters by remember { mutableStateOf(false) }

    val openDoc = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) vm.importDocument(uri)
    }

    if (state.bootMessage != null) {
        Surface(modifier = Modifier.fillMaxSize(), color = palette.bg) {
            Column(
                modifier = Modifier.fillMaxSize().padding(32.dp),
                verticalArrangement = Arrangement.Center,
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                CircularProgressIndicator(color = palette.accent)
                Spacer(Modifier.height(16.dp))
                Text(state.bootMessage ?: "", color = palette.ink, style = MaterialTheme.typography.bodyMedium)
            }
        }
        return
    }

    if (showFullPlayer) {
        FullPlayerScreen(
            state = state,
            palette = palette,
            vm = vm,
            onClose = { showFullPlayer = false },
            onShowChapters = { showChapters = true },
        )
    } else {
        Scaffold(
            containerColor = palette.bg,
            topBar = {
                TopAppBar(
                    colors = TopAppBarDefaults.topAppBarColors(
                        containerColor = palette.bg,
                        titleContentColor = palette.ink,
                        actionIconContentColor = palette.ink,
                    ),
                    title = {
                        Text(
                            if (tab == 0) "听书" else "设置",
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            fontWeight = FontWeight.SemiBold,
                        )
                    },
                    actions = {
                        if (tab == 0) {
                            IconButton(onClick = { openDoc.launch(arrayOf("*/*")) }) {
                                Icon(Icons.Rounded.Add, contentDescription = "导入电子书")
                            }
                        }
                    },
                )
            },
            bottomBar = {
                Column(modifier = Modifier.fillMaxWidth()) {
                    if (state.selectedBook != null && (state.isPlaying || state.isSynthesizing || state.hasActiveSession)) {
                        MiniPlayerBar(
                            state = state,
                            palette = palette,
                            onTogglePlay = vm::togglePlayPause,
                            onExpand = { showFullPlayer = true },
                        )
                    }
                    NavigationBar(containerColor = palette.card) {
                        NavigationBarItem(
                            selected = tab == 0,
                            onClick = { tab = 0 },
                            icon = { Icon(Icons.AutoMirrored.Rounded.MenuBook, contentDescription = null) },
                            label = { Text("书架") },
                        )
                        NavigationBarItem(
                            selected = tab == 1,
                            onClick = { tab = 1 },
                            icon = { Icon(Icons.Rounded.Settings, contentDescription = null) },
                            label = { Text("设置") },
                        )
                    }
                }
            },
        ) { padding ->
            Column(modifier = Modifier.fillMaxSize().padding(padding)) {
                state.errorMessage?.let { err ->
                    Surface(color = MaterialTheme.colorScheme.errorContainer, modifier = Modifier.fillMaxWidth()) {
                        Row(
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(err, color = MaterialTheme.colorScheme.onErrorContainer, modifier = Modifier.weight(1f), fontSize = 12.sp)
                            TextButton(onClick = vm::clearError) { Text("关闭") }
                        }
                    }
                }

                if (tab == 0) {
                    BookshelfTab(
                        state = state,
                        palette = palette,
                        onOpen = { book ->
                            vm.openBook(book)
                            showFullPlayer = true
                        },
                    )
                } else {
                    SettingsTab(state = state, palette = palette, vm = vm)
                }
            }
        }
    }

    if (showChapters) {
        val chapters = state.selectedBook?.chapters.orEmpty()
        ModalBottomSheet(
            onDismissRequest = { showChapters = false },
            containerColor = palette.bg,
        ) {
            Text("章节目录", modifier = Modifier.padding(16.dp), fontWeight = FontWeight.SemiBold, color = palette.ink)
            LazyColumn(modifier = Modifier.heightIn(max = 420.dp)) {
                items(chapters) { ch ->
                    val active = ch.index == state.chapterIndex
                    ListItem(
                        colors = ListItemDefaults.colors(
                            containerColor = if (active) palette.accent.copy(alpha = 0.12f) else Color.Transparent,
                        ),
                        headlineContent = {
                            Text(
                                ch.title,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                color = if (active) palette.accent else palette.ink,
                                fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                            )
                        },
                        trailingContent = {
                            if (active) {
                                Icon(Icons.Rounded.Check, contentDescription = null, tint = palette.accent)
                            }
                        },
                        modifier = Modifier.clickable {
                            showChapters = false
                            vm.selectChapter(ch.index, autoPlay = state.isPlaying)
                        },
                    )
                }
            }
        }
    }
}

@Composable
private fun MiniPlayerBar(
    state: UiState,
    palette: AppPalette,
    onTogglePlay: () -> Unit,
    onExpand: () -> Unit,
) {
    val book = state.selectedBook ?: return
    val totalChapters = book.chapters.size
    val totalSentences = state.chapter?.sentences?.size ?: 0
    val currentSentence = if (totalSentences > 0) state.sentenceIndex.toInt() + 1 else 0
    val progress = if (totalSentences > 0) currentSentence.toFloat() / totalSentences.toFloat() else 0f
    val subtitle = if (totalChapters > 0) {
        "第 ${state.chapterIndex.toInt() + 1}/$totalChapters 章 · $currentSentence/$totalSentences 句"
    } else {
        "$currentSentence/$totalSentences 句"
    }

    Surface(
        color = palette.card,
        shape = RoundedCornerShape(16.dp),
        border = BorderStroke(0.5.dp, palette.border),
        shadowElevation = 2.dp,
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 12.dp, vertical = 6.dp)
            .clickable(onClick = onExpand),
    ) {
        Column {
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        book.title,
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.ink,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        subtitle,
                        style = MaterialTheme.typography.bodySmall,
                        color = palette.inkMuted,
                        maxLines = 1,
                    )
                }
                Spacer(Modifier.width(8.dp))
                if (state.isSynthesizing) {
                    CircularProgressIndicator(
                        color = palette.accent,
                        modifier = Modifier.size(32.dp),
                        strokeWidth = 2.5.dp,
                    )
                } else {
                    FilledIconButton(
                        onClick = onTogglePlay,
                        colors = IconButtonDefaults.filledIconButtonColors(
                            containerColor = palette.accent,
                            contentColor = palette.onAccent,
                        ),
                    ) {
                        Icon(
                            if (state.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                            contentDescription = if (state.isPlaying) "暂停" else "播放",
                        )
                    }
                }
            }
            LinearProgressIndicator(
                progress = { progress },
                color = palette.accent,
                trackColor = palette.ink.copy(alpha = 0.08f),
                modifier = Modifier.fillMaxWidth().height(2.5.dp),
            )
        }
    }
}

@Composable
private fun BookshelfTab(state: UiState, palette: AppPalette, onOpen: (uniffi.epub_core.Book) -> Unit) {
    LazyColumn(
        modifier = Modifier.fillMaxSize().padding(horizontal = 16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
        contentPadding = PaddingValues(vertical = 12.dp),
    ) {
        items(state.books, key = { it.id }) { book ->
            val subtitle = if (book.author.isBlank()) {
                "${book.chapters.size} 章"
            } else {
                "${book.author} · ${book.chapters.size} 章"
            }
            Card(
                onClick = { onOpen(book) },
                colors = CardDefaults.cardColors(containerColor = palette.card),
                border = BorderStroke(0.5.dp, palette.border),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Text(
                        book.title,
                        style = MaterialTheme.typography.titleMedium,
                        color = palette.ink,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Spacer(Modifier.height(4.dp))
                    Text(
                        subtitle,
                        style = MaterialTheme.typography.bodySmall,
                        color = palette.inkMuted,
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun FullPlayerScreen(
    state: UiState,
    palette: AppPalette,
    vm: LibraryViewModel,
    onClose: () -> Unit,
    onShowChapters: () -> Unit,
) {
    val sentences = state.chapter?.sentences.orEmpty()
    val listState = rememberLazyListState()

    LaunchedEffect(state.sentenceIndex) {
        val idx = state.sentenceIndex.toInt()
        if (idx in sentences.indices) {
            listState.animateScrollToItem(idx)
        }
    }

    Scaffold(
        containerColor = palette.bg,
        topBar = {
            TopAppBar(
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = palette.bg,
                    titleContentColor = palette.ink,
                    navigationIconContentColor = palette.ink,
                    actionIconContentColor = palette.ink,
                ),
                navigationIcon = {
                    IconButton(onClick = onClose) {
                        Icon(Icons.Rounded.KeyboardArrowDown, contentDescription = "收起播放页")
                    }
                },
                title = {
                    Column {
                        Text(
                            state.selectedBook?.title ?: "听书",
                            fontSize = 15.sp,
                            fontWeight = FontWeight.SemiBold,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        state.chapter?.title?.let { chTitle ->
                            Text(
                                chTitle,
                                fontSize = 12.sp,
                                color = palette.inkMuted,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                },
                actions = {
                    IconButton(onClick = onShowChapters) {
                        Icon(Icons.AutoMirrored.Rounded.FormatListBulleted, contentDescription = "章节目录")
                    }
                },
            )
        },
        bottomBar = {
            Surface(color = palette.card, tonalElevation = 0.dp, border = BorderStroke(0.5.dp, palette.border)) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(
                        "${if (sentences.isEmpty()) 0 else state.sentenceIndex.toInt() + 1}/${sentences.size}",
                        style = MaterialTheme.typography.labelMedium,
                        color = palette.inkMuted,
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        IconButton(onClick = vm::previousSentence) {
                            Icon(Icons.Rounded.SkipPrevious, contentDescription = "上一句", tint = palette.ink)
                        }
                        if (state.isSynthesizing) {
                            CircularProgressIndicator(
                                color = palette.accent,
                                modifier = Modifier.size(36.dp),
                                strokeWidth = 2.5.dp,
                            )
                        } else {
                            FilledIconButton(
                                onClick = vm::togglePlayPause,
                                colors = IconButtonDefaults.filledIconButtonColors(
                                    containerColor = palette.accent,
                                    contentColor = palette.onAccent,
                                ),
                            ) {
                                Icon(
                                    if (state.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                                    contentDescription = if (state.isPlaying) "暂停" else "播放",
                                )
                            }
                        }
                        IconButton(onClick = vm::nextSentence) {
                            Icon(Icons.Rounded.SkipNext, contentDescription = "下一句", tint = palette.ink)
                        }
                    }
                    val speed = state.settings?.defaultSpeed ?: 1.0f
                    TextButton(
                        onClick = {
                            val next = when {
                                speed < 1.0f -> 1.0f
                                speed < 1.25f -> 1.25f
                                speed < 1.5f -> 1.5f
                                speed < 1.75f -> 1.75f
                                else -> 0.85f
                            }
                            vm.updateSettings { it.copy(defaultSpeed = next) }
                        },
                    ) {
                        Text("${speed}x", color = palette.accent, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        },
    ) { padding ->
        Surface(
            color = palette.card,
            shape = RoundedCornerShape(16.dp),
            border = BorderStroke(0.5.dp, palette.border),
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .padding(horizontal = 14.dp, vertical = 8.dp),
        ) {
            LazyColumn(
                state = listState,
                modifier = Modifier.fillMaxSize().padding(horizontal = 12.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
                contentPadding = PaddingValues(vertical = 14.dp),
            ) {
                itemsIndexed(sentences) { idx, text ->
                    val active = idx.toUInt() == state.sentenceIndex
                    Surface(
                        color = if (active) palette.accent.copy(alpha = 0.16f) else Color.Transparent,
                        shape = RoundedCornerShape(10.dp),
                        modifier = Modifier.fillMaxWidth().clickable { vm.jumpToSentence(idx.toUInt()) },
                    ) {
                        Text(
                            text = text,
                            fontSize = (state.settings?.fontSize ?: 17f).sp,
                            lineHeight = ((state.settings?.fontSize ?: 17f) * 1.6f).sp,
                            color = if (active) palette.ink else palette.inkMuted,
                            fontWeight = if (active) FontWeight.Medium else FontWeight.Normal,
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                        )
                    }
                }
            }
        }
    }
}

private data class EngineChoice(
    val mode: TtsEngineMode,
    val title: String,
    val subtitle: String,
    val icon: ImageVector,
)

private data class AppearanceChoice(
    val mode: AppearanceMode,
    val title: String,
    val icon: ImageVector,
)

@Composable
private fun SettingsTab(state: UiState, palette: AppPalette, vm: LibraryViewModel) {
    val cfg = state.settings ?: return
    val engines = listOf(
        EngineChoice(TtsEngineMode.OFFLINE_KOKORO, "Kokoro", "离线朗读", Icons.Rounded.GraphicEq),
        EngineChoice(TtsEngineMode.OFFLINE_ZIP_VOICE, "ZipVoice", "离线克隆", Icons.Rounded.AutoAwesome),
        EngineChoice(TtsEngineMode.SYSTEM, "系统语音", "无需下载", Icons.Rounded.RecordVoiceOver),
        EngineChoice(TtsEngineMode.ONLINE_API, "在线语音", "联网合成", Icons.Rounded.Cloud),
    )
    val appearances = listOf(
        AppearanceChoice(AppearanceMode.SYSTEM, "跟随系统", Icons.Rounded.Contrast),
        AppearanceChoice(AppearanceMode.LIGHT, "浅色", Icons.Rounded.LightMode),
        AppearanceChoice(AppearanceMode.DARK, "深色", Icons.Rounded.DarkMode),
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

        // 音色分组（Kokoro / ZipVoice 模式，右上角内嵌试听）
        val activeVoices = when (cfg.tts.mode) {
            TtsEngineMode.OFFLINE_KOKORO -> state.curatedVoices
            TtsEngineMode.OFFLINE_ZIP_VOICE -> state.zipvoiceVoices
            else -> emptyList()
        }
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
                        val selected = if (cfg.tts.mode == TtsEngineMode.OFFLINE_ZIP_VOICE) {
                            cfg.tts.zipvoiceVoice == voice
                        } else {
                            cfg.tts.kokoroVoice == voice
                        }
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable {
                                    vm.updateSettings {
                                        if (cfg.tts.mode == TtsEngineMode.OFFLINE_ZIP_VOICE) {
                                            it.copy(tts = it.tts.copy(zipvoiceVoice = voice))
                                        } else {
                                            it.copy(tts = it.tts.copy(kokoroVoice = voice))
                                        }
                                    }
                                }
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
