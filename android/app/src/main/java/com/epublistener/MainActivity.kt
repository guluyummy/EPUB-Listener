package com.epublistener

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.FormatListBulleted
import androidx.compose.material.icons.automirrored.rounded.MenuBook
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.viewmodel.compose.viewModel
import uniffi.epub_core.TtsEngineMode

private val BirchBg = Color(0xFFFAF8F2)
private val BirchPanel = Color(0xFFEFEADC)
private val BirchAccent = Color(0xFF7A5D0F)
private val BirchInk = Color(0xFF23211B)
private val BirchInkMuted = Color(0xFF23211B).copy(alpha = 0.62f)
private val BirchBorder = Color(0xFF23211B).copy(alpha = 0.09f)
private val BirchReady = Color(0xFF2E7D4F)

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
    else -> id
}

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            val birchScheme = lightColorScheme(
                primary = BirchAccent,
                onPrimary = BirchBg,
                primaryContainer = BirchAccent.copy(alpha = 0.14f),
                onPrimaryContainer = BirchAccent,
                secondary = BirchAccent,
                background = BirchBg,
                onBackground = BirchInk,
                surface = BirchBg,
                onSurface = BirchInk,
                surfaceVariant = BirchPanel,
                surfaceContainer = BirchPanel,
                surfaceContainerLow = BirchPanel,
                surfaceContainerHigh = BirchPanel,
                onSurfaceVariant = BirchInkMuted,
                outlineVariant = BirchBorder,
            )
            MaterialTheme(colorScheme = birchScheme) {
                EpubListenerRoot()
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun EpubListenerRoot(vm: LibraryViewModel = viewModel()) {
    val state by vm.state.collectAsState()
    var tab by remember { mutableIntStateOf(0) }
    var showFullPlayer by remember { mutableStateOf(false) }
    var showChapters by remember { mutableStateOf(false) }

    val openDoc = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) vm.importDocument(uri)
    }

    if (state.bootMessage != null) {
        Surface(modifier = Modifier.fillMaxSize(), color = BirchBg) {
            Column(
                modifier = Modifier.fillMaxSize().padding(32.dp),
                verticalArrangement = Arrangement.Center,
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                CircularProgressIndicator(color = BirchAccent)
                Spacer(Modifier.height(16.dp))
                Text(state.bootMessage ?: "", color = BirchInk, style = MaterialTheme.typography.bodyMedium)
            }
        }
        return
    }

    if (showFullPlayer) {
        FullPlayerScreen(
            state = state,
            vm = vm,
            onClose = { showFullPlayer = false },
            onShowChapters = { showChapters = true },
        )
    } else {
        Scaffold(
            containerColor = BirchBg,
            topBar = {
                TopAppBar(
                    colors = TopAppBarDefaults.topAppBarColors(
                        containerColor = BirchBg,
                        titleContentColor = BirchInk,
                        actionIconContentColor = BirchInk,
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
                    if (state.selectedBook != null && (state.isPlaying || state.isSynthesizing)) {
                        MiniPlayerBar(
                            state = state,
                            onTogglePlay = vm::togglePlayPause,
                            onExpand = { showFullPlayer = true },
                        )
                    }
                    NavigationBar(containerColor = BirchPanel) {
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
                        onOpen = { book ->
                            vm.openBook(book)
                            showFullPlayer = true
                        },
                    )
                } else {
                    SettingsTab(state = state, vm = vm)
                }
            }
        }
    }

    if (showChapters) {
        val chapters = state.selectedBook?.chapters.orEmpty()
        ModalBottomSheet(
            onDismissRequest = { showChapters = false },
            containerColor = BirchBg,
        ) {
            Text("章节目录", modifier = Modifier.padding(16.dp), fontWeight = FontWeight.SemiBold, color = BirchInk)
            LazyColumn(modifier = Modifier.heightIn(max = 420.dp)) {
                items(chapters) { ch ->
                    val active = ch.index == state.chapterIndex
                    ListItem(
                        colors = ListItemDefaults.colors(
                            containerColor = if (active) BirchAccent.copy(alpha = 0.12f) else Color.Transparent,
                        ),
                        headlineContent = {
                            Text(
                                ch.title,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                color = if (active) BirchAccent else BirchInk,
                                fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                            )
                        },
                        trailingContent = {
                            if (active) {
                                Icon(Icons.Rounded.Check, contentDescription = null, tint = BirchAccent)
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
        color = BirchPanel,
        shape = RoundedCornerShape(16.dp),
        border = BorderStroke(0.5.dp, BirchBorder),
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
                        color = BirchInk,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        subtitle,
                        style = MaterialTheme.typography.bodySmall,
                        color = BirchInkMuted,
                        maxLines = 1,
                    )
                }
                Spacer(Modifier.width(8.dp))
                if (state.isSynthesizing) {
                    CircularProgressIndicator(
                        color = BirchAccent,
                        modifier = Modifier.size(32.dp),
                        strokeWidth = 2.5.dp,
                    )
                } else {
                    FilledIconButton(
                        onClick = onTogglePlay,
                        colors = IconButtonDefaults.filledIconButtonColors(
                            containerColor = BirchAccent,
                            contentColor = BirchBg,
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
                color = BirchAccent,
                trackColor = BirchInk.copy(alpha = 0.08f),
                modifier = Modifier.fillMaxWidth().height(2.5.dp),
            )
        }
    }
}

@Composable
private fun BookshelfTab(state: UiState, onOpen: (uniffi.epub_core.Book) -> Unit) {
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
                colors = CardDefaults.cardColors(containerColor = BirchPanel),
                border = BorderStroke(0.5.dp, BirchBorder),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Text(
                        book.title,
                        style = MaterialTheme.typography.titleMedium,
                        color = BirchInk,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Spacer(Modifier.height(4.dp))
                    Text(
                        subtitle,
                        style = MaterialTheme.typography.bodySmall,
                        color = BirchInkMuted,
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
        containerColor = BirchBg,
        topBar = {
            TopAppBar(
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = BirchBg,
                    titleContentColor = BirchInk,
                    navigationIconContentColor = BirchInk,
                    actionIconContentColor = BirchInk,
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
                                color = BirchInkMuted,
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
            Surface(color = BirchPanel, tonalElevation = 0.dp, border = BorderStroke(0.5.dp, BirchBorder)) {
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(
                        "${if (sentences.isEmpty()) 0 else state.sentenceIndex.toInt() + 1}/${sentences.size}",
                        style = MaterialTheme.typography.labelMedium,
                        color = BirchInkMuted,
                    )
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        IconButton(onClick = vm::previousSentence) {
                            Icon(Icons.Rounded.SkipPrevious, contentDescription = "上一句", tint = BirchInk)
                        }
                        if (state.isSynthesizing) {
                            CircularProgressIndicator(
                                color = BirchAccent,
                                modifier = Modifier.size(36.dp),
                                strokeWidth = 2.5.dp,
                            )
                        } else {
                            FilledIconButton(
                                onClick = vm::togglePlayPause,
                                colors = IconButtonDefaults.filledIconButtonColors(
                                    containerColor = BirchAccent,
                                    contentColor = BirchBg,
                                ),
                            ) {
                                Icon(
                                    if (state.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                                    contentDescription = if (state.isPlaying) "暂停" else "播放",
                                )
                            }
                        }
                        IconButton(onClick = vm::nextSentence) {
                            Icon(Icons.Rounded.SkipNext, contentDescription = "下一句", tint = BirchInk)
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
                        Text("${speed}x", color = BirchAccent, fontWeight = FontWeight.SemiBold)
                    }
                }
            }
        },
    ) { padding ->
        Surface(
            color = BirchPanel,
            shape = RoundedCornerShape(16.dp),
            border = BorderStroke(0.5.dp, BirchBorder),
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
                        color = if (active) BirchAccent.copy(alpha = 0.16f) else Color.Transparent,
                        shape = RoundedCornerShape(10.dp),
                        modifier = Modifier.fillMaxWidth().clickable { vm.jumpToSentence(idx.toUInt()) },
                    ) {
                        Text(
                            text = text,
                            fontSize = (state.settings?.fontSize ?: 17f).sp,
                            lineHeight = ((state.settings?.fontSize ?: 17f) * 1.6f).sp,
                            color = if (active) BirchInk else BirchInkMuted,
                            fontWeight = if (active) FontWeight.Medium else FontWeight.Normal,
                            modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun SettingsTab(state: UiState, vm: LibraryViewModel) {
    val cfg = state.settings ?: return
    val engines = listOf(
        TtsEngineMode.OFFLINE_KOKORO to "本地语音",
        TtsEngineMode.SYSTEM to "系统语音",
        TtsEngineMode.ONLINE_API to "在线语音",
    )

    LazyColumn(
        modifier = Modifier.fillMaxSize().padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        item {
            Text("朗读引擎", style = MaterialTheme.typography.titleSmall, color = BirchInkMuted)
        }
        item {
            Surface(
                color = BirchPanel,
                shape = RoundedCornerShape(14.dp),
                border = BorderStroke(0.5.dp, BirchBorder),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column {
                    engines.forEachIndexed { idx, (mode, label) ->
                        val selected = cfg.tts.mode == mode
                        Surface(color = if (selected) BirchAccent.copy(alpha = 0.12f) else Color.Transparent) {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable { vm.updateSettings { it.copy(tts = it.tts.copy(mode = mode)) } }
                                    .padding(horizontal = 16.dp, vertical = 14.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(
                                    label,
                                    color = if (selected) BirchAccent else BirchInk,
                                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                    modifier = Modifier.weight(1f),
                                )
                                if (selected) {
                                    Icon(Icons.Rounded.Check, contentDescription = null, tint = BirchAccent)
                                }
                            }
                        }
                        if (idx < engines.lastIndex) {
                            HorizontalDivider(color = BirchBorder)
                        }
                    }
                    HorizontalDivider(color = BirchBorder)
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text("状态", color = BirchInkMuted, modifier = Modifier.weight(1f))
                        Text("已就绪", color = BirchReady, fontWeight = FontWeight.Medium)
                    }
                }
            }
        }

        if (cfg.tts.mode == TtsEngineMode.OFFLINE_KOKORO) {
            item {
                Text("音色", style = MaterialTheme.typography.titleSmall, color = BirchInkMuted)
            }
            item {
                Surface(
                    color = BirchPanel,
                    shape = RoundedCornerShape(14.dp),
                    border = BorderStroke(0.5.dp, BirchBorder),
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Column {
                        state.curatedVoices.forEachIndexed { idx, voice ->
                            val selected = cfg.tts.kokoroVoice == voice
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clickable { vm.updateSettings { it.copy(tts = it.tts.copy(kokoroVoice = voice)) } }
                                    .padding(horizontal = 16.dp, vertical = 12.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Text(
                                    voiceDisplayName(voice),
                                    color = if (selected) BirchAccent else BirchInk,
                                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
                                    modifier = Modifier.weight(1f),
                                )
                                if (selected) {
                                    Icon(Icons.Rounded.Check, contentDescription = null, tint = BirchAccent)
                                }
                            }
                            if (idx < state.curatedVoices.lastIndex) {
                                HorizontalDivider(color = BirchBorder)
                            }
                        }
                    }
                }
            }
        }

        item {
            Button(
                onClick = vm::testVoice,
                enabled = !state.isSynthesizing,
                colors = ButtonDefaults.buttonColors(
                    containerColor = BirchAccent,
                    contentColor = BirchBg,
                ),
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(if (state.isSynthesizing) "合成中…" else "测试发音")
            }
            state.statusBanner?.let {
                Spacer(Modifier.height(6.dp))
                Text(it, style = MaterialTheme.typography.bodySmall, color = BirchInkMuted)
            }
        }
    }
}
