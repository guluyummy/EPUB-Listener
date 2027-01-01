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
            // Keep `.aneTailCpu` (Noise + Tail iSTFT on fp32 CPU, zero Metal GPU phase blur).
            // Because long paragraphs are internally split into <= 45-char sub-chunks (~250-380
            // acoustic frames, well below the 640-frame fp16 onset threshold), `.float16`
            // Vocoder runs ~2.2x faster with identical articulation clarity.
            englishG2P.preload()
            let mgr = KokoroAneManager(
                variant: .mandarin,
                defaultVoice: targetVoice,
                directory: dir,
                computeUnits: .aneTailCpu,
                version: .legacy,
                vocoderPrecision: .float16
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
        let clampedSpeed = max(0.5, min(2.0, speed))

        // Pack whole sentences up to 90 chars (~450-550 acoustic frames, safely below the
        // 640-frame fp16 Vocoder threshold). Sentences <= 90 chars are NEVER split mid-sentence
        // at commas or spaces, eliminating any intra-sentence choppiness.
        let subChunks = splitIntoWholeSentencePacks(text, maxChars: 90)
        guard subChunks.count > 1 else {
            let tnNormalized = NemoTextNormalizer.normalize(text, language: .mandarin)
            let bilingualInput = englishG2P.phonemizeEnglishWords(in: tnNormalized)
            return try await mgr.synthesize(text: bilingualInput, voice: targetVoice, speed: clampedSpeed)
        }

        var combinedSamples: [Float] = []
        var sampleRate = 24_000
        for (idx, chunk) in subChunks.enumerated() {
            let tnNormalized = NemoTextNormalizer.normalize(chunk.text, language: .mandarin)
            let bilingualInput = englishG2P.phonemizeEnglishWords(in: tnNormalized)
            let res = try await mgr.synthesizeDetailed(text: bilingualInput, voice: targetVoice, speed: clampedSpeed)
            sampleRate = res.sampleRate
            let trimmed = trimAndFadeEdges(res.samples, keepLeading: idx == 0)
            combinedSamples.append(contentsOf: trimmed)
            if idx + 1 < subChunks.count {
                let pauseSamples = Int(Double(sampleRate) * chunk.pauseSeconds)
                if pauseSamples > 0 {
                    combinedSamples.append(contentsOf: repeatElement(Float(0), count: pauseSamples))
                }
            }
        }

        if combinedSamples.isEmpty {
            let tnNormalized = NemoTextNormalizer.normalize(text, language: .mandarin)
            let bilingualInput = englishG2P.phonemizeEnglishWords(in: tnNormalized)
            return try await mgr.synthesize(text: bilingualInput, voice: targetVoice, speed: clampedSpeed)
        }

        return try AudioWAV.data(from: combinedSamples, sampleRate: Double(sampleRate), normalize: false)
    }

    private struct SubChunk {
        let text: String
        let pauseSeconds: Double
    }

    private func splitIntoWholeSentencePacks(_ text: String, maxChars: Int) -> [SubChunk] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxChars else {
            return [SubChunk(text: trimmed, pauseSeconds: 0)]
        }

        let sentenceEnds: Set<Character> = ["。", "！", "？", "!", "?", "；", ";", "…"]
        let clauseEnds: Set<Character> = ["，", ",", "、", "：", ":"]
        let closers: Set<Character> = ["”", "」", "』", "》", "）", ")", "\"", "'"]

        // 1. Split strictly at full sentence boundaries.
        var sentences: [SubChunk] = []
        var cur = ""
        let chars = Array(trimmed)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            cur.append(ch)
            if sentenceEnds.contains(ch) {
                while i + 1 < chars.count && closers.contains(chars[i + 1]) {
                    i += 1
                    cur.append(chars[i])
                }
                let piece = cur.trimmingCharacters(in: .whitespacesAndNewlines)
                if !piece.isEmpty {
                    sentences.append(SubChunk(text: piece, pauseSeconds: 0.12))
                }
                cur = ""
            }
            i += 1
        }
        let tail = cur.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty {
            sentences.append(SubChunk(text: tail, pauseSeconds: 0.12))
        }

        // 2. Only split a single oversized sentence (> maxChars) at a balanced comma.
        var units: [SubChunk] = []
        for item in sentences {
            if item.text.count <= maxChars {
                units.append(item)
                continue
            }
            var seg = ""
            let sChars = Array(item.text)
            let halfTarget = max(45, item.text.count / 2)
            for j in 0..<sChars.count {
                let c = sChars[j]
                seg.append(c)
                if clauseEnds.contains(c) && seg.count >= halfTarget {
                    let p = seg.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !p.isEmpty {
                        units.append(SubChunk(text: p, pauseSeconds: 0.05))
                    }
                    seg = ""
                } else if seg.count >= maxChars {
                    let nextIsAscii = (j + 1 < sChars.count) && sChars[j + 1].isASCII && sChars[j + 1].isLetter
                    if !nextIsAscii {
                        let p = seg.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !p.isEmpty {
                            units.append(SubChunk(text: p, pauseSeconds: 0.03))
                        }
                        seg = ""
                    }
                }
            }
            let rem = seg.trimmingCharacters(in: .whitespacesAndNewlines)
            if !rem.isEmpty {
                units.append(SubChunk(text: rem, pauseSeconds: item.pauseSeconds))
            } else if !units.isEmpty {
                let last = units.removeLast()
                units.append(SubChunk(text: last.text, pauseSeconds: item.pauseSeconds))
            }
        }

        // 3. Greedily pack consecutive whole sentences into one pass up to maxChars.
        var packed: [SubChunk] = []
        for item in units {
            if let last = packed.last, last.text.count + item.text.count <= maxChars {
                packed[packed.count - 1] = SubChunk(
                    text: last.text + item.text,
                    pauseSeconds: item.pauseSeconds
                )
            } else {
                packed.append(item)
            }
        }
        return packed.isEmpty ? [SubChunk(text: trimmed, pauseSeconds: 0)] : packed
    }

    private func trimAndFadeEdges(_ samples: [Float], keepLeading: Bool) -> [Float] {
        guard samples.count > 480 else { return samples }
        let threshold: Float = 0.0025
        var start = 0
        if !keepLeading {
            while start < samples.count && abs(samples[start]) < threshold {
                start += 1
            }
            start = max(0, start - 240)
        }
        var end = samples.count - 1
        while end > start && abs(samples[end]) < threshold {
            end -= 1
        }
        end = min(samples.count - 1, end + 360)
        var slice = Array(samples[start...end])
        let fadeLen = min(240, slice.count / 4) // 10 ms at 24 kHz
        if fadeLen > 1 {
            if !keepLeading {
                for i in 0..<fadeLen {
                    slice[i] *= Float(i) / Float(fadeLen)
                }
            }
            for i in 0..<fadeLen {
                slice[slice.count - 1 - i] *= Float(i) / Float(fadeLen)
            }
        }
        return slice
    }
}
