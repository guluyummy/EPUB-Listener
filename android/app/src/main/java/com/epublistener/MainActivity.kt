package com.epublistener

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.MenuBook
import androidx.compose.material.icons.rounded.Add
import androidx.compose.material.icons.rounded.Settings
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.viewmodel.compose.viewModel
import com.epublistener.ui.*
import uniffi.epub_core.AppLanguage
import uniffi.epub_core.AppearanceMode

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
    val l10n = L10n(state.settings?.language ?: AppLanguage.SYSTEM)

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
        EpubListenerRoot(vm = vm, state = state, palette = palette, l10n = l10n)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun EpubListenerRoot(vm: LibraryViewModel, state: UiState, palette: AppPalette, l10n: L10n) {
    var tab by remember { mutableIntStateOf(0) }
    var showFullPlayer by remember { mutableStateOf(false) }
    var showChapters by remember { mutableStateOf(false) }

    val openDoc = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) vm.importDocument(uri)
    }

    val bootMsg = state.bootMessage
    if (bootMsg != null) {
        Surface(modifier = Modifier.fillMaxSize(), color = palette.bg) {
            Column(
                modifier = Modifier.fillMaxSize().padding(32.dp),
                verticalArrangement = Arrangement.Center,
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                CircularProgressIndicator(color = palette.accent)
                Spacer(Modifier.height(16.dp))
                Text(bootMsg, color = palette.ink, style = MaterialTheme.typography.bodyMedium)
            }
        }
        return
    }

    if (showFullPlayer) {
        FullPlayerScreen(
            state = state,
            palette = palette,
            l10n = l10n,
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
                            if (tab == 0) l10n.t("听书", "Listen") else l10n.t("设置", "Settings"),
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            fontWeight = FontWeight.SemiBold,
                        )
                    },
                    actions = {
                        if (tab == 0) {
                            IconButton(onClick = { openDoc.launch(arrayOf("*/*")) }) {
                                Icon(Icons.Rounded.Add, contentDescription = l10n.t("导入电子书", "Import Book"))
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
                            l10n = l10n,
                            onTogglePlay = vm::togglePlayPause,
                            onExpand = { showFullPlayer = true },
                            onDismiss = vm::dismissMiniPlayer,
                        )
                    }
                    NavigationBar(containerColor = palette.card) {
                        NavigationBarItem(
                            selected = tab == 0,
                            onClick = { tab = 0 },
                            icon = { Icon(Icons.AutoMirrored.Rounded.MenuBook, contentDescription = null) },
                            label = { Text(l10n.t("书架", "Library")) },
                        )
                        NavigationBarItem(
                            selected = tab == 1,
                            onClick = { tab = 1 },
                            icon = { Icon(Icons.Rounded.Settings, contentDescription = null) },
                            label = { Text(l10n.t("设置", "Settings")) },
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
                            TextButton(onClick = vm::clearError) { Text(l10n.t("关闭", "Close")) }
                        }
                    }
                }

                if (tab == 0) {
                    BookshelfTab(
                        state = state,
                        palette = palette,
                        l10n = l10n,
                        onOpen = { book ->
                            vm.openBook(book)
                            showFullPlayer = true
                        },
                        onRemove = vm::removeBook,
                    )
                } else {
                    SettingsTab(state = state, palette = palette, l10n = l10n, vm = vm)
                }
            }
        }
    }

    if (showChapters) {
        ChapterListSheet(
            state = state,
            palette = palette,
            l10n = l10n,
            onDismiss = { showChapters = false },
            onSelectChapter = { idx -> vm.selectChapter(idx, autoPlay = state.isPlaying) },
        )
    }
}
