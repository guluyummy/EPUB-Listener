package com.epublistener

import android.app.Application
import android.net.Uri
import android.provider.OpenableColumns
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import uniffi.epub_core.AppSettings
import uniffi.epub_core.Book
import uniffi.epub_core.ChapterContent
import uniffi.epub_core.EpubCoreEngine
import uniffi.epub_core.PlaybackProgress
import uniffi.epub_core.TtsConfig
import uniffi.epub_core.TtsEngineMode
import uniffi.epub_core.coreVersion
import java.io.File
import java.io.FileOutputStream

data class UiState(
    val bootMessage: String? = "正在准备语音资源…",
    val coreVersion: String = "",
    val books: List<Book> = emptyList(),
    val selectedBook: Book? = null,
    val chapter: ChapterContent? = null,
    val chapterIndex: UInt = 0u,
    val sentenceIndex: UInt = 0u,
    val isPlaying: Boolean = false,
    val hasActiveSession: Boolean = false,
    val isSynthesizing: Boolean = false,
    val settings: AppSettings? = null,
    val curatedVoices: List<String> = emptyList(),
    val statusBanner: String? = null,
    val errorMessage: String? = null,
)

class LibraryViewModel(application: Application) : AndroidViewModel(application) {
    companion object {
        init {
            // Load ONNX Runtime & sherpa-onnx C-API before Rust epub_core so dlopen finds them instantly.
            runCatching { System.loadLibrary("onnxruntime") }
            runCatching { System.loadLibrary("sherpa-onnx-c-api") }
            System.loadLibrary("epub_core")
        }
    }

    private val _state = MutableStateFlow(UiState())
    val state: StateFlow<UiState> = _state.asStateFlow()

    private var engine: EpubCoreEngine? = null
    private var playJob: Job? = null
    private var prefetchJob: Job? = null
    private val prefetchCache = java.util.concurrent.ConcurrentHashMap<String, ByteArray>()
    private var hasPaused = false

    private val audio = AudioPlayerManager(application) {
        viewModelScope.launch(Dispatchers.Main) {
            advanceNextSentence()
        }
    }

    init {
        viewModelScope.launch {
            initializeApp()
        }
    }

    private suspend fun initializeApp() = withContext(Dispatchers.IO) {
        try {
            val ctx = getApplication<Application>()
            val kokoroDir = BundledModelInstaller.installIfNeeded(ctx) { done, total ->
                _state.update { it.copy(bootMessage = "首次启动准备语音资源 ($done/$total)…") }
            }
            val matchaDir = BundledModelInstaller.installMatchaIfNeeded(ctx) { done, total ->
                _state.update { it.copy(bootMessage = "准备 Matcha 语音资源 ($done/$total)…") }
            }

            val dataDir = File(ctx.filesDir, "epub_listener_rust")
            val eng = EpubCoreEngine(dataDir.absolutePath)
            engine = eng

            // Ensure bundled Kokoro INT8 & Matcha directories are wired into Rust settings.
            var cfg = eng.getSettings()
            var needsSave = false
            var updatedTts: TtsConfig = cfg.tts
            if (updatedTts.kokoroModelDir.isBlank() || !File(updatedTts.kokoroModelDir).exists()) {
                updatedTts = updatedTts.copy(
                    mode = TtsEngineMode.OFFLINE_KOKORO,
                    kokoroModelDir = kokoroDir.absolutePath,
                    executionProvider = "cpu",
                    numThreads = 4u,
                )
                needsSave = true
            }
            if (matchaDir != null && (updatedTts.matchaModelDir.isBlank() || !File(updatedTts.matchaModelDir).exists())) {
                updatedTts = updatedTts.copy(matchaModelDir = matchaDir.absolutePath)
                needsSave = true
            }
            if (needsSave) {
                cfg = cfg.copy(tts = updatedTts)
                eng.saveSettings(cfg)
            }

            var books = eng.listBooks()
            if (books.isEmpty()) {
                runCatching { eng.importDemoBook() }
                books = eng.listBooks()
            }

            val firstBook = books.firstOrNull()
            val progress = firstBook?.let { eng.getProgress(it.id) }
            val chIdx = progress?.chapterIndex ?: 0u
            val sIdx = progress?.sentenceIndex ?: 0u
            val chapter = firstBook?.let { runCatching { eng.loadChapter(it.id, chIdx) }.getOrNull() }

            _state.update {
                it.copy(
                    bootMessage = null,
                    coreVersion = coreVersion(),
                    books = books,
                    selectedBook = firstBook,
                    chapter = chapter,
                    chapterIndex = chIdx,
                    sentenceIndex = sIdx,
                    settings = cfg,
                    curatedVoices = eng.curatedKokoroVoices(),
                )
            }
        } catch (e: Exception) {
            _state.update { it.copy(bootMessage = null, errorMessage = "初始化失败: ${e.message}") }
        }
    }

    fun importDocument(uri: Uri) {
        val eng = engine ?: return
        viewModelScope.launch(Dispatchers.IO) {
            try {
                val ctx = getApplication<Application>()
                val name = queryDisplayName(uri) ?: "imported.epub"
                val tmp = File(ctx.cacheDir, name)
                ctx.contentResolver.openInputStream(uri)?.use { input ->
                    FileOutputStream(tmp).use { output -> input.copyTo(output) }
                } ?: throw IllegalStateException("无法读取所选文件")

                val book = eng.importBook(tmp.absolutePath)
                tmp.delete()
                val updatedBooks = eng.listBooks()
                val chapter = eng.loadChapter(book.id, 0u)
                _state.update {
                    it.copy(
                        books = updatedBooks,
                        selectedBook = book,
                        chapter = chapter,
                        chapterIndex = 0u,
                        sentenceIndex = 0u,
                        statusBanner = "已导入《${book.title}》",
                        errorMessage = null,
                    )
                }
            } catch (e: Exception) {
                _state.update { it.copy(errorMessage = "导入失败: ${e.message}") }
            }
        }
    }

    fun openBook(book: Book) {
        val eng = engine ?: return
        stopPlayback()
        viewModelScope.launch(Dispatchers.IO) {
            val progress = eng.getProgress(book.id)
            val chIdx = progress?.chapterIndex ?: 0u
            val sIdx = progress?.sentenceIndex ?: 0u
            val chapter = runCatching { eng.loadChapter(book.id, chIdx) }.getOrNull()
            _state.update {
                it.copy(
                    selectedBook = book,
                    chapter = chapter,
                    chapterIndex = chIdx,
                    sentenceIndex = sIdx,
                    errorMessage = null,
                )
            }
        }
    }

    fun selectChapter(index: UInt, autoPlay: Boolean = false) {
        val eng = engine ?: return
        val book = _state.value.selectedBook ?: return
        stopPlayback()
        viewModelScope.launch(Dispatchers.IO) {
            val chapter = runCatching { eng.loadChapter(book.id, index) }.getOrNull()
            _state.update {
                it.copy(chapter = chapter, chapterIndex = index, sentenceIndex = 0u)
            }
            if (autoPlay && chapter != null && chapter.sentences.isNotEmpty()) {
                withContext(Dispatchers.Main) { startCurrentSentence() }
            }
        }
    }

    fun jumpToSentence(index: UInt) {
        hasPaused = false
        _state.update { it.copy(sentenceIndex = index) }
        saveCurrentProgress()
        startCurrentSentence()
    }

    fun togglePlayPause() {
        val cur = _state.value
        if (cur.isPlaying) {
            hasPaused = true
            audio.pause()
            _state.update { it.copy(isPlaying = false) }
            saveCurrentProgress()
        } else {
            if (hasPaused && audio.resume()) {
                hasPaused = false
                _state.update { it.copy(isPlaying = true) }
                return
            }
            startCurrentSentence()
        }
    }

    fun previousSentence() {
        val cur = _state.value
        if (cur.sentenceIndex > 0u) {
            jumpToSentence(cur.sentenceIndex - 1u)
        } else if (cur.chapterIndex > 0u) {
            selectChapter(cur.chapterIndex - 1u, autoPlay = cur.isPlaying)
        }
    }

    fun nextSentence() {
        val cur = _state.value
        val total = cur.chapter?.sentences?.size?.toUInt() ?: 0u
        if (cur.sentenceIndex + 1u < total) {
            jumpToSentence(cur.sentenceIndex + 1u)
        } else {
            val totalChapters = cur.selectedBook?.chapters?.size?.toUInt() ?: 0u
            if (cur.chapterIndex + 1u < totalChapters) {
                selectChapter(cur.chapterIndex + 1u, autoPlay = true)
            }
        }
    }

    fun updateSettings(transform: (AppSettings) -> AppSettings) {
        val eng = engine ?: return
        val current = _state.value.settings ?: return
        val updated = transform(current)
        _state.update { it.copy(settings = updated) }
        viewModelScope.launch(Dispatchers.IO) {
            runCatching { eng.saveSettings(updated) }
        }
    }

    private fun splitSpeed(mode: TtsEngineMode, requested: Float): Pair<Float, Float> {
        return if ((mode == TtsEngineMode.OFFLINE_KOKORO || mode == TtsEngineMode.OFFLINE_MATCHA) &&
            (requested > 1.15f || requested < 0.85f)
        ) {
            1.0f to requested.coerceIn(0.5f, 2.5f)
        } else {
            requested to 1.0f
        }
    }

    fun testVoice() {
        val eng = engine ?: return
        val cfg = _state.value.settings ?: return
        val sample = "你好，听书语音已就绪。"
        if (cfg.tts.mode == TtsEngineMode.SYSTEM) {
            audio.speakSystem(sample, cfg.defaultSpeed)
            return
        }
        val (synthSpeed, playbackRate) = splitSpeed(cfg.tts.mode, cfg.defaultSpeed)
        viewModelScope.launch {
            _state.update { it.copy(isSynthesizing = true, errorMessage = null) }
            val result = withContext(Dispatchers.IO) {
                runCatching { eng.synthesizeSentence(sample, synthSpeed) }
            }
            _state.update { it.copy(isSynthesizing = false) }
            result.onSuccess { wav ->
                audio.playWavBytes(wav.audioBytes, playbackRate)
                _state.update { it.copy(statusBanner = "正在播放测试音频") }
            }.onFailure { err ->
                _state.update { it.copy(errorMessage = err.message) }
            }
        }
    }

    fun dismissMiniPlayer() {
        stopPlayback()
    }

    fun removeBook(book: Book) {
        val eng = engine ?: return
        val wasSelected = _state.value.selectedBook?.id == book.id
        if (wasSelected) {
            stopPlayback()
        }
        viewModelScope.launch(Dispatchers.IO) {
            try {
                eng.removeBook(book.id)
                val updated = eng.listBooks()
                if (wasSelected) {
                    val nextBook = updated.firstOrNull()
                    val progress = nextBook?.let { eng.getProgress(it.id) }
                    val chIdx = progress?.chapterIndex ?: 0u
                    val sIdx = progress?.sentenceIndex ?: 0u
                    val chapter = nextBook?.let { runCatching { eng.loadChapter(it.id, chIdx) }.getOrNull() }
                    _state.update {
                        it.copy(
                            books = updated,
                            selectedBook = nextBook,
                            chapter = chapter,
                            chapterIndex = chIdx,
                            sentenceIndex = sIdx,
                        )
                    }
                } else {
                    _state.update { it.copy(books = updated) }
                }
            } catch (e: Exception) {
                _state.update { it.copy(errorMessage = "移除书籍失败: ${e.message}") }
            }
        }
    }

    fun clearError() {
        _state.update { it.copy(errorMessage = null) }
    }

    private fun stopPlayback() {
        playJob?.cancel()
        prefetchJob?.cancel()
        hasPaused = false
        audio.stop()
        _state.update { it.copy(isPlaying = false, hasActiveSession = false, isSynthesizing = false) }
    }

    private fun startCurrentSentence() {
        val eng = engine ?: return
        val cur = _state.value
        val sentences = cur.chapter?.sentences ?: return
        val idx = cur.sentenceIndex.toInt()
        if (idx !in sentences.indices) return
        val sentence = sentences[idx]
        val cfg = cur.settings ?: return

        playJob?.cancel()
        hasPaused = false
        _state.update { it.copy(isPlaying = true, hasActiveSession = true, errorMessage = null) }

        if (cfg.tts.mode == TtsEngineMode.SYSTEM) {
            audio.speakSystem(sentence, cfg.defaultSpeed)
            return
        }

        val (synthSpeed, playbackRate) = splitSpeed(cfg.tts.mode, cfg.defaultSpeed)
        val cacheKey = "${cur.chapterIndex}:$idx:${cfg.tts.mode}:${cfg.tts.kokoroVoice}:$synthSpeed"
        val cached = prefetchCache.remove(cacheKey)
        if (cached != null) {
            audio.playWavBytes(cached, playbackRate)
            schedulePrefetch(cur.chapterIndex, idx + 1, sentences, cfg, synthSpeed)
            return
        }

        playJob = viewModelScope.launch {
            _state.update { it.copy(isSynthesizing = true) }
            val res = withContext(Dispatchers.IO) {
                runCatching { eng.synthesizeSentence(sentence, synthSpeed) }
            }
            _state.update { it.copy(isSynthesizing = false) }
            res.onSuccess { wav ->
                audio.playWavBytes(wav.audioBytes, playbackRate)
                schedulePrefetch(cur.chapterIndex, idx + 1, sentences, cfg, synthSpeed)
            }.onFailure { err ->
                _state.update { it.copy(isPlaying = false, errorMessage = err.message) }
            }
        }
    }

    private fun schedulePrefetch(
        chapterIdx: UInt,
        startIdx: Int,
        sentences: List<String>,
        cfg: AppSettings,
        synthSpeed: Float,
    ) {
        val eng = engine ?: return
        prefetchJob?.cancel()
        val endIdx = (startIdx + 3).coerceAtMost(sentences.size)
        if (startIdx >= endIdx) return
        // Prune stale cache entries outside the active lookahead window.
        val keep = (startIdx until endIdx).map {
            "$chapterIdx:$it:${cfg.tts.mode}:${cfg.tts.kokoroVoice}:$synthSpeed"
        }.toSet()
        prefetchCache.keys.retainAll(keep)

        prefetchJob = viewModelScope.launch(Dispatchers.IO) {
            for (i in startIdx until endIdx) {
                val key = "$chapterIdx:$i:${cfg.tts.mode}:${cfg.tts.kokoroVoice}:$synthSpeed"
                if (prefetchCache.containsKey(key)) continue
                val res = runCatching { eng.synthesizeSentence(sentences[i], synthSpeed) }.getOrNull()
                if (res != null) {
                    prefetchCache[key] = res.audioBytes
                }
            }
        }
    }

    private fun advanceNextSentence() {
        val cur = _state.value
        if (!cur.isPlaying) return
        val total = cur.chapter?.sentences?.size?.toUInt() ?: 0u
        if (cur.sentenceIndex + 1u < total) {
            _state.update { it.copy(sentenceIndex = it.sentenceIndex + 1u) }
            saveCurrentProgress()
            startCurrentSentence()
        } else {
            val totalChapters = cur.selectedBook?.chapters?.size?.toUInt() ?: 0u
            if (cur.chapterIndex + 1u < totalChapters) {
                selectChapter(cur.chapterIndex + 1u, autoPlay = true)
            } else {
                _state.update { it.copy(isPlaying = false) }
                saveCurrentProgress()
            }
        }
    }

    private fun saveCurrentProgress() {
        val eng = engine ?: return
        val cur = _state.value
        val book = cur.selectedBook ?: return
        val speed = cur.settings?.defaultSpeed ?: 1.0f
        viewModelScope.launch(Dispatchers.IO) {
            runCatching {
                eng.saveProgress(
                    PlaybackProgress(
                        bookId = book.id,
                        chapterIndex = cur.chapterIndex,
                        sentenceIndex = cur.sentenceIndex,
                        speed = speed,
                        speakerId = 0,
                        updatedAtMs = 0L,
                    )
                )
            }
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        val cursor = getApplication<Application>().contentResolver.query(uri, null, null, null, null)
        return cursor?.use {
            if (it.moveToFirst()) {
                val idx = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0) it.getString(idx) else null
            } else {
                null
            }
        }
    }

    override fun onCleared() {
        super.onCleared()
        audio.release()
    }
}
