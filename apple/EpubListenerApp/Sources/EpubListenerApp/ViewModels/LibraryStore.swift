import EpubCoreBindings
import Foundation
import SwiftUI

/// Main view model bridging SwiftUI views (iOS & macOS) to Rust `EpubCoreEngine` (UniFFI),
/// offline Kokoro CoreML (`KokoroCoreMLService` via FluidAudio), and native `AudioEnginePlayer`.
@MainActor
final class LibraryStore: ObservableObject {
    @Published var books: [Book] = []
    @Published var selectedBookId: String?
    @Published var currentChapter: ChapterContent?
    @Published var currentChapterIndex: UInt32 = 0
    @Published var currentSentenceIndex: UInt32 = 0
    @Published var isPlaying: Bool = false
    @Published var hasActiveSession: Bool = false
    @Published var isSynthesizing: Bool = false
    @Published var isLoadingChapter: Bool = false
    @Published var isKokoroBundled: Bool = false
    @Published var isMatchaBundled: Bool = false
    @Published var curatedVoices: [String] = [
        "zf_001", "zf_002", "zf_003", "zf_004", "zf_005",
        "zm_009", "zm_010", "zm_011", "af_maple", "af_sol",
    ]
    @Published var settings: AppSettings = AppSettings(
        fontSize: 17.0,
        readerMode: true,
        defaultSpeed: 1.0,
        appearance: .system,
        language: .system,
        tts: TtsConfig(
            mode: .offlineKokoro,
            provider: .openAi,
            baseUrl: "https://api.openai.com/v1/audio/speech",
            apiKey: "",
            model: "tts-1",
            voice: "alloy",
            kokoroModelDir: "",
            kokoroVoice: "zf_001",
            matchaModelDir: "",
            executionProvider: "coreml-ane",
            numThreads: 4,
            denoiseLevel: .light
        )
    )
    @Published var statusBanner: String?
    @Published var errorMessage: String?
    @Published var coverCache: [String: PlatformImage] = [:]

    let coreVersion: String
    private let engine: EpubCoreEngine?
    private let audio = AudioEnginePlayer()
    private let kokoroCoreML = KokoroCoreMLService()
    private var playbackGeneration: UInt64 = 0
    private var hasPausedPlayback = false
    private var prefetchTask: Task<Void, Never>?
    private var prefetchCache: [String: Data] = [:]

    var selectedBook: Book? {
        books.first { $0.id == selectedBookId }
    }

    var preferredColorScheme: ColorScheme? {
        switch settings.appearance {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var l10n: L10n {
        L10n(settings.language)
    }

    init() {
        self.coreVersion = EpubCoreBindings.coreVersion()
        let baseDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dataDir = baseDir.appendingPathComponent("EpubListenerRust", isDirectory: true)
        do {
            let eng = try EpubCoreEngine(dataDir: dataDir.path)
            self.engine = eng
            self.books = eng.listBooks()
            self.settings = eng.getSettings()
            if let resURL = Bundle.main.resourceURL {
                let matchaDir = resURL.appendingPathComponent("MatchaModels", isDirectory: true)
                let acoustic = matchaDir.appendingPathComponent("model-steps-3.onnx")
                if FileManager.default.fileExists(atPath: acoustic.path) {
                    self.isMatchaBundled = true
                    if self.settings.tts.matchaModelDir != matchaDir.path {
                        self.settings.tts.matchaModelDir = matchaDir.path
                        try? eng.saveSettings(settings: self.settings)
                    }
                }
            }
            self.curatedVoices = eng.curatedKokoroVoices()
            self.audio.setSpeed(self.settings.defaultSpeed)

            if self.books.isEmpty, let demo = try? eng.importDemoBook() {
                self.books = eng.listBooks()
                self.selectedBookId = demo.id
                Task { await self.openBook(demo) }
            } else if let first = self.books.first {
                self.selectedBookId = first.id
                Task { await self.openBook(first) }
            }

            for book in self.books where book.hasCover {
                self.loadCoverAsync(bookId: book.id)
            }
        } catch {
            self.engine = nil
            self.errorMessage = "初始化失败: \(error.localizedDescription)"
        }

        Task {
            let bundled = await kokoroCoreML.isBundledModelAvailable
            await MainActor.run {
                self.isKokoroBundled = bundled
            }
            if bundled && settings.tts.mode == .offlineKokoro {
                try? await kokoroCoreML.prepareIfNeeded(voice: settings.tts.kokoroVoice)
            }
        }

        audio.onSentenceFinished = { [weak self] in
            self?.advanceToNextSentence()
        }
        audio.onRemoteTogglePlayPause = { [weak self] in
            self?.togglePlayPause()
        }
        audio.onRemoteNext = { [weak self] in
            self?.nextSentence()
        }
        audio.onRemotePrevious = { [weak self] in
            self?.previousSentence()
        }
    }

    /// Import a file that was already synchronously copied into our local tmp sandbox
    /// (e.g. by `UIDocumentPickerViewController(asCopy: true)`).
    func importStagedBook(at stagedURL: URL) {
        guard let engine else {
            errorMessage = "核心引擎未初始化，无法导入"
            return
        }
        errorMessage = nil
        statusBanner = "正在导入《\(stagedURL.deletingPathExtension().lastPathComponent)》…"
        let stageDir = stagedURL.deletingLastPathComponent()

        Task.detached(priority: .userInitiated) {
            defer { try? FileManager.default.removeItem(at: stageDir) }
            do {
                let book = try engine.importBook(sourcePath: stagedURL.path)
                let updated = engine.listBooks()
                await MainActor.run {
                    self.books = updated
                    self.selectedBookId = book.id
                    self.statusBanner = "已导入《\(book.title)》（\(book.chapters.count) 章）"
                    if book.hasCover {
                        self.loadCoverAsync(bookId: book.id)
                    }
                    Task { await self.openBook(book) }
                }
            } catch {
                await MainActor.run {
                    self.statusBanner = nil
                    self.errorMessage = "导入失败: \(error.localizedDescription)"
                }
            }
        }
    }

    func importBook(from url: URL) {
        guard let engine else { return }
        errorMessage = nil
        // Acquire security scope synchronously on the caller's turn before hopping off-main.
        let accessed = url.startAccessingSecurityScopedResource()
        Task.detached(priority: .userInitiated) {
            defer {
                if accessed {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            // Copy via NSFileCoordinator into local tmp sandbox first so iCloud Drive,
            // Files providers, and security-scoped URLs are 100% readable by Rust std::fs.
            let stageDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("epub_import_\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: stageDir) }

            do {
                try FileManager.default.createDirectory(at: stageDir, withIntermediateDirectories: true)
                let stagedURL = stageDir.appendingPathComponent(url.lastPathComponent)

                var coordinatorError: NSError?
                var copyError: Error?
                let coordinator = NSFileCoordinator()
                coordinator.coordinate(readingItemAt: url, options: [], error: &coordinatorError) { readableURL in
                    do {
                        if FileManager.default.fileExists(atPath: stagedURL.path) {
                            try FileManager.default.removeItem(at: stagedURL)
                        }
                        try FileManager.default.copyItem(at: readableURL, to: stagedURL)
                    } catch {
                        copyError = error
                    }
                }
                if (coordinatorError ?? copyError) != nil {
                    // Fallback: direct Data read (handles some third-party FileProvider URLs).
                    let raw = try Data(contentsOf: url)
                    try raw.write(to: stagedURL, options: .atomic)
                }

                let book = try engine.importBook(sourcePath: stagedURL.path)
                let updated = engine.listBooks()
                await MainActor.run {
                    self.books = updated
                    self.selectedBookId = book.id
                    self.statusBanner = "已导入《\(book.title)》（\(book.chapters.count) 章）"
                    if book.hasCover {
                        self.loadCoverAsync(bookId: book.id)
                    }
                    Task { await self.openBook(book) }
                }
            } catch {
                await MainActor.run {
                    self.errorMessage = "导入失败: \(error.localizedDescription)"
                }
            }
        }
    }

    func importDemoBook() {
        guard let engine else { return }
        errorMessage = nil
        Task.detached(priority: .userInitiated) {
            do {
                let book = try engine.importDemoBook()
                let updated = engine.listBooks()
                await MainActor.run {
                    self.books = updated
                    self.selectedBookId = book.id
                    Task { await self.openBook(book) }
                }
            } catch {
                await MainActor.run {
                    self.errorMessage = "加载示例书失败: \(error.localizedDescription)"
                }
            }
        }
    }

    func removeBook(_ book: Book) {
        guard let engine else { return }
        if selectedBookId == book.id {
            stopPlayback()
            currentChapter = nil
            selectedBookId = nil
        }
        do {
            try engine.removeBook(bookId: book.id)
            books = engine.listBooks()
            coverCache.removeValue(forKey: book.id)
            if selectedBookId == nil, let next = books.first {
                selectedBookId = next.id
                Task { await openBook(next) }
            }
        } catch {
            errorMessage = "删除失败: \(error.localizedDescription)"
        }
    }

    func openBook(_ book: Book) async {
        guard let engine else { return }
        stopPlayback()
        selectedBookId = book.id
        isLoadingChapter = true
        errorMessage = nil

        let progress = engine.getProgress(bookId: book.id)
        let targetChapter = progress?.chapterIndex ?? 0
        let targetSentence = progress?.sentenceIndex ?? 0
        if let speed = progress?.speed {
            settings.defaultSpeed = speed
            audio.setSpeed(speed)
        }

        await loadChapter(bookId: book.id, chapterIndex: targetChapter, sentenceIndex: targetSentence, autoPlay: false)
    }

    func selectChapter(_ index: UInt32, autoPlay: Bool = false) {
        guard let bookId = selectedBookId else { return }
        stopPlayback()
        Task {
            await loadChapter(bookId: bookId, chapterIndex: index, sentenceIndex: 0, autoPlay: autoPlay)
        }
    }

    private func loadChapter(bookId: String, chapterIndex: UInt32, sentenceIndex: UInt32, autoPlay: Bool) async {
        guard let engine else { return }
        isLoadingChapter = true
        prefetchCache.removeAll()
        let content: Result<ChapterContent, Error> = await Task.detached(priority: .userInitiated) {
            Result { try engine.loadChapter(bookId: bookId, chapterIndex: chapterIndex) }
        }.value

        isLoadingChapter = false
        switch content {
        case .success(let chapter):
            currentChapter = chapter
            currentChapterIndex = chapterIndex
            let maxSentence = chapter.sentences.isEmpty ? 0 : UInt32(chapter.sentences.count - 1)
            currentSentenceIndex = min(sentenceIndex, maxSentence)
            persistProgress()
            if autoPlay && !chapter.sentences.isEmpty {
                startPlayingCurrentSentence()
            } else if !chapter.sentences.isEmpty {
                schedulePrefetchWindow(
                    gen: playbackGeneration,
                    startIndex: Int(currentSentenceIndex),
                    count: 3
                )
            }
        case .failure(let err):
            errorMessage = "加载章节失败: \(err.localizedDescription)"
        }
    }

    func togglePlayPause() {
        if isPlaying {
            isPlaying = false
            hasPausedPlayback = true
            audio.pause()
            updateNowPlaying()
            persistProgress()
        } else {
            if hasPausedPlayback && audio.resume() {
                hasPausedPlayback = false
                isPlaying = true
                updateNowPlaying()
                return
            }
            guard let chapter = currentChapter, !chapter.sentences.isEmpty else { return }
            startPlayingCurrentSentence()
        }
    }

    func jumpToSentence(_ index: UInt32) {
        guard let chapter = currentChapter, Int(index) < chapter.sentences.count else { return }
        hasPausedPlayback = false
        currentSentenceIndex = index
        persistProgress()
        startPlayingCurrentSentence()
    }

    func previousSentence() {
        hasPausedPlayback = false
        if currentSentenceIndex > 0 {
            jumpToSentence(currentSentenceIndex - 1)
        } else if currentChapterIndex > 0 {
            selectChapter(currentChapterIndex - 1, autoPlay: isPlaying)
        }
    }

    func nextSentence() {
        hasPausedPlayback = false
        guard let chapter = currentChapter else { return }
        if Int(currentSentenceIndex) + 1 < chapter.sentences.count {
            jumpToSentence(currentSentenceIndex + 1)
        } else if let book = selectedBook, Int(currentChapterIndex) + 1 < book.chapters.count {
            selectChapter(currentChapterIndex + 1, autoPlay: true)
        }
    }

    func setSpeed(_ speed: Float) {
        settings.defaultSpeed = speed
        audio.setSpeed(speed)
        saveSettings()
        persistProgress()
        if isPlaying && settings.tts.mode == .system {
            startPlayingCurrentSentence()
        }
    }

    func toggleReaderMode() {
        settings.readerMode.toggle()
        saveSettings()
    }

    func saveSettings() {
        guard let engine else { return }
        do {
            try engine.saveSettings(settings: settings)
        } catch {
            errorMessage = "保存设置失败: \(error.localizedDescription)"
        }
    }

    /// Keep neural TTS (Kokoro / Matcha) at natural 1.0x articulation when user selects
    /// fast (>= 1.2x) or very slow (< 0.85x) speed so dense English IPA phonemes never
    /// collapse to 1-frame (25 ms) duration and get swallowed; apply the playback rate cleanly
    /// in AVAudioUnitTimePitch instead.
    private func splitSpeed(for mode: TtsEngineMode, requested: Float) -> (synthSpeed: Float, playbackRate: Float) {
        switch mode {
        case .offlineKokoro, .offlineMatcha:
            if requested > 1.15 || requested < 0.85 {
                return (1.0, max(0.5, min(2.5, requested)))
            }
            return (requested, 1.0)
        case .onlineApi, .system:
            return (requested, 1.0)
        }
    }

    func testVoice() {
        let sample = "你好，听书语音已就绪。"
        if settings.tts.mode == .system {
            audio.speakSystem(text: sample, speed: settings.defaultSpeed)
            statusBanner = "正在播放测试音频"
            return
        }
        isSynthesizing = true
        let mode = settings.tts.mode
        let voice = settings.tts.kokoroVoice
        let (synthSpeed, playbackRate) = splitSpeed(for: mode, requested: settings.defaultSpeed)

        Task {
            do {
                let data = try await synthesizeAudioBytes(text: sample, mode: mode, voice: voice, speed: synthSpeed)
                await MainActor.run {
                    self.isSynthesizing = false
                    do {
                        try self.audio.playAudioData(data, speed: playbackRate)
                        self.statusBanner = "正在播放测试音频"
                    } catch {
                        self.errorMessage = "音频播放失败: \(error.localizedDescription)"
                    }
                }
            } catch {
                await MainActor.run {
                    self.isSynthesizing = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func stopPlayback() {
        playbackGeneration &+= 1
        hasPausedPlayback = false
        prefetchTask?.cancel()
        isPlaying = false
        hasActiveSession = false
        isSynthesizing = false
        audio.stop()
        updateNowPlaying()
    }

    private func synthesizeAudioBytes(text: String, mode: TtsEngineMode, voice: String, speed: Float) async throws -> Data {
        switch mode {
        case .offlineKokoro:
            return try await kokoroCoreML.synthesize(text: text, voice: voice, speed: speed)
        case .offlineMatcha:
            guard let engine else {
                throw NSError(domain: "LibraryStore", code: -1, userInfo: [NSLocalizedDescriptionKey: "Rust 引擎未初始化"])
            }
            return try await Task.detached(priority: .userInitiated) {
                let res = try engine.synthesizeSentence(text: text, speed: speed)
                return Data(res.audioBytes)
            }.value
        case .onlineApi:
            guard let engine else {
                throw NSError(domain: "LibraryStore", code: -1, userInfo: [NSLocalizedDescriptionKey: "Rust 引擎未初始化"])
            }
            return try await Task.detached(priority: .userInitiated) {
                let res = try engine.synthesizeSentence(text: text, speed: speed)
                return Data(res.audioBytes)
            }.value
        case .system:
            throw NSError(domain: "LibraryStore", code: -2, userInfo: [NSLocalizedDescriptionKey: "系统语音模式不走 WAV 合成"])
        }
    }

    private func startPlayingCurrentSentence() {
        guard let chapter = currentChapter,
              Int(currentSentenceIndex) < chapter.sentences.count else {
            return
        }

        playbackGeneration &+= 1
        hasPausedPlayback = false
        let gen = playbackGeneration
        let sentence = chapter.sentences[Int(currentSentenceIndex)]
        let mode = settings.tts.mode
        let voice = settings.tts.kokoroVoice
        let speed = settings.defaultSpeed
        let (synthSpeed, playbackRate) = splitSpeed(for: mode, requested: speed)
        isPlaying = true
        hasActiveSession = true
        errorMessage = nil
        updateNowPlaying()

        if mode == .system {
            audio.speakSystem(text: sentence, speed: speed)
            return
        }

        evictStalePrefetchCache()
        let cacheKey = "\(currentChapterIndex):\(currentSentenceIndex):\(mode):\(voice):\(synthSpeed)"
        if let cached = prefetchCache.removeValue(forKey: cacheKey) {
            do {
                try audio.playAudioData(cached, speed: playbackRate)
                schedulePrefetchNext(gen: gen)
                return
            } catch {
                // Fall through to fresh synthesis.
            }
        }

        isSynthesizing = true
        Task {
            do {
                let data = try await synthesizeAudioBytes(text: sentence, mode: mode, voice: voice, speed: synthSpeed)
                await MainActor.run {
                    guard self.playbackGeneration == gen else { return }
                    self.isSynthesizing = false
                    do {
                        try self.audio.playAudioData(data, speed: playbackRate)
                        self.schedulePrefetchNext(gen: gen)
                    } catch {
                        self.isPlaying = false
                        self.errorMessage = "播放合成音频失败: \(error.localizedDescription)"
                    }
                }
            } catch {
                await MainActor.run {
                    guard self.playbackGeneration == gen else { return }
                    self.isSynthesizing = false
                    self.isPlaying = false
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func evictStalePrefetchCache() {
        let mode = settings.tts.mode
        let voice = settings.tts.kokoroVoice
        let (synthSpeed, _) = splitSpeed(for: mode, requested: settings.defaultSpeed)
        let keepKeys: Set<String> = [
            "\(currentChapterIndex):\(currentSentenceIndex):\(mode):\(voice):\(synthSpeed)",
            "\(currentChapterIndex):\(currentSentenceIndex + 1):\(mode):\(voice):\(synthSpeed)",
            "\(currentChapterIndex):\(currentSentenceIndex + 2):\(mode):\(voice):\(synthSpeed)",
            "\(currentChapterIndex):\(currentSentenceIndex + 3):\(mode):\(voice):\(synthSpeed)",
        ]
        prefetchCache = prefetchCache.filter { keepKeys.contains($0.key) }
    }

    private func schedulePrefetchNext(gen: UInt64) {
        schedulePrefetchWindow(gen: gen, startIndex: Int(currentSentenceIndex) + 1, count: 2)
    }

    private func schedulePrefetchWindow(gen: UInt64, startIndex: Int, count: Int) {
        let mode = settings.tts.mode
        guard mode != .system,
              let chapter = currentChapter,
              count > 0 else { return }

        let voice = settings.tts.kokoroVoice
        let (synthSpeed, _) = splitSpeed(for: mode, requested: settings.defaultSpeed)
        let chapterIdx = currentChapterIndex
        let endIndex = min(startIndex + count, chapter.sentences.count)
        guard startIndex < endIndex else { return }

        var targets: [(String, String)] = []
        for idx in startIndex..<endIndex {
            let key = "\(chapterIdx):\(idx):\(mode):\(voice):\(synthSpeed)"
            if prefetchCache[key] == nil {
                targets.append((key, chapter.sentences[idx]))
            }
        }
        guard !targets.isEmpty else { return }

        prefetchTask?.cancel()
        prefetchTask = Task(priority: .utility) {
            for (key, text) in targets {
                if Task.isCancelled { return }
                if let data = try? await synthesizeAudioBytes(text: text, mode: mode, voice: voice, speed: synthSpeed) {
                    if Task.isCancelled { return }
                    await MainActor.run {
                        guard self.playbackGeneration == gen else { return }
                        self.prefetchCache[key] = data
                    }
                }
            }
        }
    }

    private func advanceToNextSentence() {
        guard isPlaying, let chapter = currentChapter else { return }
        if Int(currentSentenceIndex) + 1 < chapter.sentences.count {
            currentSentenceIndex += 1
            persistProgress()
            startPlayingCurrentSentence()
        } else if let book = selectedBook, Int(currentChapterIndex) + 1 < book.chapters.count {
            selectChapter(currentChapterIndex + 1, autoPlay: true)
        } else {
            isPlaying = false
            hasPausedPlayback = false
            updateNowPlaying()
            persistProgress()
        }
    }

    private func persistProgress() {
        guard let engine, let bookId = selectedBookId else { return }
        let progress = PlaybackProgress(
            bookId: bookId,
            chapterIndex: currentChapterIndex,
            sentenceIndex: currentSentenceIndex,
            speed: settings.defaultSpeed,
            speakerId: 0,
            updatedAtMs: 0
        )
        try? engine.saveProgress(progress: progress)
    }

    private func updateNowPlaying() {
        guard let book = selectedBook else { return }
        let chapterTitle = currentChapter?.title ?? book.title
        audio.updateNowPlaying(bookTitle: book.title, chapterTitle: chapterTitle, isPlaying: isPlaying)
    }

    private func loadCoverAsync(bookId: String) {
        guard let engine, coverCache[bookId] == nil else { return }
        Task.detached(priority: .utility) {
            if let bytes = try? engine.getBookCover(bookId: bookId),
               let img = PlatformImage(data: Data(bytes)) {
                await MainActor.run {
                    self.coverCache[bookId] = img
                }
            }
        }
    }
}
