package com.epublistener.ui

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
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.epublistener.LibraryViewModel
import com.epublistener.UiState
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MiniPlayerBar(
    state: UiState,
    palette: AppPalette,
    l10n: L10n,
    onTogglePlay: () -> Unit,
    onExpand: () -> Unit,
    onDismiss: () -> Unit,
) {
    val book = state.selectedBook ?: return
    val totalChapters = book.chapters.size
    val totalSentences = state.chapter?.sentences?.size ?: 0
    val currentSentence = if (totalSentences > 0) state.sentenceIndex.toInt() + 1 else 0
    val progress = if (totalSentences > 0) currentSentence.toFloat() / totalSentences.toFloat() else 0f
    val subtitle = l10n.miniProgress(state.chapterIndex.toInt() + 1, totalChapters, currentSentence, totalSentences)

    val dismissState = rememberSwipeToDismissBoxState(
        confirmValueChange = { value ->
            if (value != SwipeToDismissBoxValue.Settled) {
                onDismiss()
                true
            } else {
                false
            }
        },
    )

    SwipeToDismissBox(
        state = dismissState,
        enableDismissFromStartToEnd = true,
        enableDismissFromEndToStart = true,
        backgroundContent = {},
    ) {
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
                                contentDescription = if (state.isPlaying) l10n.t("暂停", "Pause") else l10n.t("播放", "Play"),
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
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun FullPlayerScreen(
    state: UiState,
    palette: AppPalette,
    l10n: L10n,
    vm: LibraryViewModel,
    onClose: () -> Unit,
    onShowChapters: () -> Unit,
) {
    val sentences = state.chapter?.sentences.orEmpty()
    val listState = rememberLazyListState()
    val coroutineScope = rememberCoroutineScope()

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
                        Icon(Icons.Rounded.KeyboardArrowDown, contentDescription = l10n.t("收起播放页", "Dismiss"))
                    }
                },
                title = {
                    Column {
                        Text(
                            state.selectedBook?.title ?: l10n.t("听书", "Listen"),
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
                        Icon(Icons.AutoMirrored.Rounded.FormatListBulleted, contentDescription = l10n.t("章节目录", "Chapters"))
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
            Box(modifier = Modifier.fillMaxSize()) {
                LazyColumn(
                    state = listState,
                    modifier = Modifier.fillMaxSize().padding(horizontal = 12.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                    contentPadding = PaddingValues(top = 14.dp, bottom = 68.dp),
                ) {
                    itemsIndexed(sentences) { idx, text ->
                        val active = idx.toUInt() == state.sentenceIndex
                        Surface(
                            color = if (active) palette.accent.copy(alpha = 0.11f) else Color.Transparent,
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
                if (sentences.isNotEmpty()) {
                    SmallFloatingActionButton(
                        onClick = {
                            val idx = state.sentenceIndex.toInt()
                            if (idx in sentences.indices) {
                                coroutineScope.launch { listState.animateScrollToItem(idx) }
                            }
                        },
                        containerColor = palette.card,
                        contentColor = palette.ink,
                        shape = RoundedCornerShape(999.dp),
                        modifier = Modifier
                            .align(Alignment.BottomEnd)
                            .padding(14.dp),
                    ) {
                        Icon(
                            Icons.Rounded.MyLocation,
                            contentDescription = l10n.t("定位到当前播放", "Locate current playback"),
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ChapterListSheet(
    state: UiState,
    palette: AppPalette,
    l10n: L10n,
    onDismiss: () -> Unit,
    onSelectChapter: (UInt) -> Unit,
) {
    val chapters = state.selectedBook?.chapters.orEmpty()
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        containerColor = palette.bg,
    ) {
        Text(l10n.t("章节目录", "Chapters"), modifier = Modifier.padding(16.dp), fontWeight = FontWeight.SemiBold, color = palette.ink)
        LazyColumn(modifier = Modifier.heightIn(max = 420.dp)) {
            items(chapters) { ch ->
                val active = ch.index == state.chapterIndex
                ListItem(
                    colors = ListItemDefaults.colors(containerColor = Color.Transparent),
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
                        onDismiss()
                        onSelectChapter(ch.index)
                    },
                )
            }
        }
    }
}
