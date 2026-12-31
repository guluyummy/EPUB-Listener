import FluidAudio
import Foundation

/// Offline Kokoro-82M v1.1-zh CoreML TTS service powered by `FluidAudio` (`KokoroAneManager`).
///
/// Loads the 7-stage CoreML `.mlmodelc` chain + Mandarin G2P dictionaries + g2pW disambiguator
/// + curated `.bin` voice packs directly from the app bundle's `KokoroModels/` folder with
/// zero runtime network calls.
actor KokoroCoreMLService {
    private var manager: KokoroAneManager?
    private var initializedVoice: String?
    private let englishG2P = EnglishLexiconG2P()

    var isBundledModelAvailable: Bool {
        bundledModelsRoot() != nil
    }

    func bundledModelsRoot() -> URL? {
        if let resURL = Bundle.main.resourceURL {
            let candidate = resURL.appendingPathComponent("KokoroModels", isDirectory: true)
            let vocab = candidate
                .appendingPathComponent("kokoro-82m-coreml/ANE-zh/vocab.json")
            if FileManager.default.fileExists(atPath: vocab.path) {
                return candidate
            }
        }
        return nil
    }

    func prepareIfNeeded(voice: String) async throws {
        let targetVoice = voice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "zf_001" : voice
        if manager != nil {
            if initializedVoice != targetVoice, let mgr = manager {
                await mgr.setDefaultVoice(targetVoice)
                initializedVoice = targetVoice
            }
            return
        }

        let dir = bundledModelsRoot()
        let mgr = KokoroAneManager(
            variant: .mandarin,
            defaultVoice: targetVoice,
            directory: dir,
            computeUnits: .default,
            version: .legacy,
            vocoderPrecision: .float16
        )
        try await mgr.initialize(preloadVoices: [targetVoice])
        self.manager = mgr
        self.initializedVoice = targetVoice
    }

    func synthesize(text: String, voice: String, speed: Float) async throws -> Data {
        try await prepareIfNeeded(voice: voice)
        guard let mgr = manager else {
            throw NSError(
                domain: "KokoroCoreMLService",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "Kokoro CoreML 引擎未初始化"]
            )
        }
        let targetVoice = voice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "zf_001" : voice
        let bilingualInput = englishG2P.phonemizeEnglishWords(in: text)
        return try await mgr.synthesize(text: bilingualInput, voice: targetVoice, speed: max(0.5, min(2.0, speed)))
    }
}
