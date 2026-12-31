import FluidAudio
import Foundation

/// Offline Kokoro-82M v1.1-zh CoreML TTS service powered by `FluidAudio` (`KokoroAneManager`).
///
/// Loads the 7-stage CoreML `.mlmodelc` chain + Mandarin G2P dictionaries + g2pW disambiguator
/// + curated `.bin` voice packs directly from the app bundle's `KokoroModels/` folder with
/// zero runtime network calls.
actor KokoroCoreMLService {
    private var manager: KokoroAneManager?
    private var initTask: Task<KokoroAneManager, Error>?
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
        if let mgr = manager {
            if initializedVoice != targetVoice {
                await mgr.setDefaultVoice(targetVoice)
                initializedVoice = targetVoice
            }
            return
        }

        if let existingTask = initTask {
            let mgr = try await existingTask.value
            self.manager = mgr
            if initializedVoice != targetVoice {
                await mgr.setDefaultVoice(targetVoice)
                initializedVoice = targetVoice
            }
            return
        }

        let dir = bundledModelsRoot()
        let task = Task<KokoroAneManager, Error> {
            // Always use `.aneTailCpu` (Noise + Tail iSTFT on fp32 CPU) instead of `.default`
            // (`.aneTailGpu` on iOS <= 26): Metal GPU phase accumulation in KokoroNoise_v2 /
            // KokoroTail_v2 drops SNR to ~20 dB (local windows 12 dB) and causes muffled /
            // slurred speech on real iPhones, whereas `.aneTailCpu` + fp32 Vocoder_v2 is
            // bit-exact with pure CPU fp32 (SNR 999 dB) and faster.
            let mgr = KokoroAneManager(
                variant: .mandarin,
                defaultVoice: targetVoice,
                directory: dir,
                computeUnits: .aneTailCpu,
                version: .legacy,
                vocoderPrecision: .float32
            )
            try await mgr.initialize(preloadVoices: [targetVoice])
            return mgr
        }
        self.initTask = task
        do {
            let mgr = try await task.value
            self.manager = mgr
            self.initializedVoice = targetVoice
            self.initTask = nil
        } catch {
            self.initTask = nil
            throw error
        }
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
        // Normalize Chinese numbers/currencies BEFORE inserting English IPA so Nemo TN
        // does not alter IPA stress/vowel symbols.
        let tnNormalized = NemoTextNormalizer.normalize(text, language: .mandarin)
        let bilingualInput = englishG2P.phonemizeEnglishWords(in: tnNormalized)
        return try await mgr.synthesize(text: bilingualInput, voice: targetVoice, speed: max(0.5, min(2.0, speed)))
    }
}
