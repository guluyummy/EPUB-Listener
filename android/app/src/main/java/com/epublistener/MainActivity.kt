package com.epublistener

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material.icons.Icons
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

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContent {
            val darkScheme = darkColorScheme(
                primary = Color(0xFF93ACF5),
                background = Color(0xFF131314),
                surface = Color(0xFF131314),
                surfaceContainer = Color(0xFF1E1F20),
                onSurface = Color(0xFFE3E3E3),
                onSurfaceVariant = Color(0xFF9AA0A6),
            )
            MaterialTheme(colorScheme = darkScheme) {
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
    var showChapters by remember { mutableStateOf(false) }

    val openDoc = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) vm.importDocument(uri)
    }

    if (state.bootMessage != null) {
        Surface(modifier = Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.background) {
            Column(
                modifier = Modifier.fillMaxSize().padding(32.dp),
                verticalArrangement = Arrangement.Center,
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                CircularProgressIndicator()
                Spacer(Modifier.height(16.dp))
                Text(state.bootMessage ?: "", style = MaterialTheme.typography.bodyMedium)
            }
        }
        return
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = {
                    Text(
                        when (tab) {
                            0 -> "书架 · Rust"
                            1 -> state.chapter?.title ?: state.selectedBook?.title ?: "正在听"
                            else -> "引擎设置"
                        },
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                },
                actions = {
                    if (tab == 0) {
                        IconButton(onClick = { openDoc.launch(arrayOf("*/*")) }) {
                            Icon(Icons.Rounded.Add, contentDescription = "导入电子书")
                        }
                    } else if (tab == 1 && state.selectedBook != null) {
                        IconButton(onClick = { showChapters = true }) {
                            Icon(Icons.Rounded.FormatListBulleted, contentDescription = "章节目录")
                        }
                    }
                },
            )
        },
        bottomBar = {
            NavigationBar {
                NavigationBarItem(
                    selected = tab == 0,
                    onClick = { tab = 0 },
                    icon = { Icon(Icons.Rounded.MenuBook, contentDescription = null) },
                    label = { Text("书架") },
                )
                NavigationBarItem(
                    selected = tab == 1,
                    onClick = { tab = 1 },
                    icon = { Icon(Icons.Rounded.Headphones, contentDescription = null) },
                    label = { Text("正在听") },
                )
                NavigationBarItem(
                    selected = tab == 2,
                    onClick = { tab = 2 },
                    icon = { Icon(Icons.Rounded.Settings, contentDescription = null) },
                    label = { Text("设置") },
                )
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

            when (tab) {
                0 -> BookshelfTab(
                    state = state,
                    onOpen = { book ->
                        vm.openBook(book)
                        tab = 1
                    },
                )
                1 -> ReaderTab(state = state, vm = vm)
                else -> SettingsTab(state = state, vm = vm)
            }
        }
    }

    if (showChapters) {
        val chapters = state.selectedBook?.chapters.orEmpty()
        ModalBottomSheet(onDismissRequest = { showChapters = false }) {
            Text("章节目录", modifier = Modifier.padding(16.dp), fontWeight = FontWeight.SemiBold)
            LazyColumn(modifier = Modifier.heightIn(max = 420.dp)) {
                items(chapters) { ch ->
                    ListItem(
                        headlineContent = { Text(ch.title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
                        trailingContent = {
                            if (ch.index == state.chapterIndex) {
                                Icon(Icons.Rounded.Check, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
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
private fun BookshelfTab(state: UiState, onOpen: (uniffi.epub_core.Book) -> Unit) {
    LazyColumn(
        modifier = Modifier.fillMaxSize().padding(horizontal = 16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
        contentPadding = PaddingValues(vertical = 12.dp),
    ) {
        items(state.books, key = { it.id }) { book ->
            Card(
                onClick = { onOpen(book) },
                modifier = Modifier.fillMaxWidth(),
            ) {
                Column(modifier = Modifier.padding(16.dp)) {
                    Text(book.title, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Spacer(Modifier.height(4.dp))
                    Text(
                        "${book.author.ifBlank { "未知作者" }} · ${book.chapters.size} 章",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
        item {
            Text(
                "Rust Core v${state.coreVersion} · Kokoro-82M INT8 (10 精选音色)",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(top = 8.dp),
            )
        }
    }
}

@Composable
private fun ReaderTab(state: UiState, vm: LibraryViewModel) {
    val sentences = state.chapter?.sentences.orEmpty()
    val listState = rememberLazyListState()

    LaunchedEffect(state.sentenceIndex) {
        val idx = state.sentenceIndex.toInt()
        if (idx in sentences.indices) {
            listState.animateScrollToItem(idx)
        }
    }

    Column(modifier = Modifier.fillMaxSize()) {
        LazyColumn(
            state = listState,
            modifier = Modifier.weight(1f).padding(horizontal = 16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
            contentPadding = PaddingValues(vertical = 12.dp),
        ) {
            itemsIndexed(sentences) { idx, text ->
                val active = idx.toUInt() == state.sentenceIndex
                Surface(
                    color = if (active) MaterialTheme.colorScheme.primary.copy(alpha = 0.22f) else Color.Transparent,
                    shape = MaterialTheme.shapes.medium,
                    modifier = Modifier.fillMaxWidth().clickable { vm.jumpToSentence(idx.toUInt()) },
                ) {
                    Text(
                        text = text,
                        fontSize = (state.settings?.fontSize ?: 17f).sp,
                        lineHeight = ((state.settings?.fontSize ?: 17f) * 1.55f).sp,
                        color = if (active) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(horizontal = 12.dp, vertical = 8.dp),
                    )
                }
            }
        }

        Surface(tonalElevation = 4.dp, modifier = Modifier.fillMaxWidth()) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    "${if (sentences.isEmpty()) 0 else state.sentenceIndex.toInt() + 1}/${sentences.size}",
                    style = MaterialTheme.typography.labelMedium,
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    IconButton(onClick = vm::previousSentence) {
                        Icon(Icons.Rounded.SkipPrevious, contentDescription = "上一句")
                    }
                    if (state.isSynthesizing) {
                        CircularProgressIndicator(modifier = Modifier.size(32.dp), strokeWidth = 2.5.dp)
                    } else {
                        FilledIconButton(onClick = vm::togglePlayPause) {
                            Icon(
                                if (state.isPlaying) Icons.Rounded.Pause else Icons.Rounded.PlayArrow,
                                contentDescription = if (state.isPlaying) "暂停" else "播放",
                            )
                        }
                    }
                    IconButton(onClick = vm::nextSentence) {
                        Icon(Icons.Rounded.SkipNext, contentDescription = "下一句")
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
                    Text("${speed}x")
                }
            }
        }
    }
}

@Composable
private fun SettingsTab(state: UiState, vm: LibraryViewModel) {
    val cfg = state.settings ?: return
    LazyColumn(
        modifier = Modifier.fillMaxSize().padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        item {
            Text("离线语音引擎（内置 Kokoro INT8 · 骁龙优化）", style = MaterialTheme.typography.titleSmall)
        }
        item {
            SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
                val modes = listOf(
                    TtsEngineMode.OFFLINE_KOKORO to "Kokoro 离线",
                    TtsEngineMode.SYSTEM to "系统语音",
                    TtsEngineMode.ONLINE_API to "在线 API",
                )
                modes.forEachIndexed { idx, (mode, label) ->
                    SegmentedButton(
                        selected = cfg.tts.mode == mode,
                        onClick = { vm.updateSettings { it.copy(tts = it.tts.copy(mode = mode)) } },
                        shape = SegmentedButtonDefaults.itemShape(index = idx, count = modes.size),
                    ) {
                        Text(label, maxLines = 1)
                    }
                }
            }
        }
        if (cfg.tts.mode == TtsEngineMode.OFFLINE_KOKORO) {
            item {
                Text("骁龙计算后端（Execution Provider）", style = MaterialTheme.typography.labelLarge)
                Spacer(Modifier.height(6.dp))
                SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
                    val providers = listOf("cpu" to "CPU / XNNPACK（推荐）", "nnapi" to "NNAPI（实验）")
                    providers.forEachIndexed { idx, (p, label) ->
                        SegmentedButton(
                            selected = cfg.tts.executionProvider == p,
                            onClick = { vm.updateSettings { it.copy(tts = it.tts.copy(executionProvider = p)) } },
                            shape = SegmentedButtonDefaults.itemShape(index = idx, count = providers.size),
                        ) { Text(label) }
                    }
                }
            }
            item {
                Text("CPU 推理线程数：${cfg.tts.numThreads} 核", style = MaterialTheme.typography.labelLarge)
                Spacer(Modifier.height(6.dp))
                SingleChoiceSegmentedButtonRow(modifier = Modifier.fillMaxWidth()) {
                    val threads = listOf(2u, 4u, 6u, 8u)
                    threads.forEachIndexed { idx, t ->
                        SegmentedButton(
                            selected = cfg.tts.numThreads == t,
                            onClick = { vm.updateSettings { it.copy(tts = it.tts.copy(numThreads = t)) } },
                            shape = SegmentedButtonDefaults.itemShape(index = idx, count = threads.size),
                        ) { Text("${t} 核") }
                    }
                }
            }
            item {
                Text("精选内置音色（${state.curatedVoices.size} 款）", style = MaterialTheme.typography.labelLarge)
            }
            items(state.curatedVoices) { voice ->
                ListItem(
                    headlineContent = { Text(voice) },
                    trailingContent = {
                        if (cfg.tts.kokoroVoice == voice) {
                            Icon(Icons.Rounded.Check, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                        }
                    },
                    modifier = Modifier.clickable {
                        vm.updateSettings { it.copy(tts = it.tts.copy(kokoroVoice = voice)) }
                    },
                )
            }
        }
        item {
            Button(
                onClick = vm::testVoice,
                enabled = !state.isSynthesizing,
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(if (state.isSynthesizing) "正在合成测试音频…" else "测试离线发音")
            }
            state.statusBanner?.let {
                Spacer(Modifier.height(6.dp))
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.primary)
            }
        }
    }
}
