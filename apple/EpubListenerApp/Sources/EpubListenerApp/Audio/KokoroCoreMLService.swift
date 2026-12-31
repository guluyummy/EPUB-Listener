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
        let clampedSpeed = max(0.5, min(2.0, speed))

        // Split long paragraphs internally into crisp <= 45-char sub-clauses so every
        // Kokoro BiLSTM/ALBERT pass stays in its short-utterance sweet spot (< ~160 phonemes)
        // and never drifts into slurred articulation halfway through a paragraph.
        let subChunks = splitIntoCrispSubChunks(text, maxChars: 45)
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
            let trimmed = trimSilenceEdges(res.samples, keepLeading: idx == 0)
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

    private func splitIntoCrispSubChunks(_ text: String, maxChars: Int) -> [SubChunk] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxChars else {
            return [SubChunk(text: trimmed, pauseSeconds: 0)]
        }

        let sentenceEnds: Set<Character> = ["。", "！", "？", "!", "?", "；", ";", "…"]
        let clauseEnds: Set<Character> = ["，", ",", "、", "：", ":"]
        let closers: Set<Character> = ["”", "」", "』", "》", "）", ")", "\"", "'"]

        // First break at sentence boundaries.
        var atomic: [SubChunk] = []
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
                    atomic.append(SubChunk(text: piece, pauseSeconds: 0.16))
                }
                cur = ""
            }
            i += 1
        }
        let tail = cur.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty {
            atomic.append(SubChunk(text: tail, pauseSeconds: 0.16))
        }

        // Break any still-long sentence at clause punctuation (or soft midpoint).
        var refined: [SubChunk] = []
        for item in atomic {
            if item.text.count <= maxChars {
                refined.append(item)
                continue
            }
            var seg = ""
            let sChars = Array(item.text)
            for j in 0..<sChars.count {
                let c = sChars[j]
                seg.append(c)
                if clauseEnds.contains(c) && seg.count >= 16 {
                    let p = seg.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !p.isEmpty {
                        refined.append(SubChunk(text: p, pauseSeconds: 0.08))
                    }
                    seg = ""
                } else if c == " " && seg.count >= 34 {
                    let p = seg.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !p.isEmpty {
                        refined.append(SubChunk(text: p, pauseSeconds: 0.04))
                    }
                    seg = ""
                } else if seg.count >= maxChars {
                    let nextIsAscii = (j + 1 < sChars.count) && sChars[j + 1].isASCII && sChars[j + 1].isLetter
                    if !nextIsAscii {
                        let p = seg.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !p.isEmpty {
                            refined.append(SubChunk(text: p, pauseSeconds: 0.04))
                        }
                        seg = ""
                    }
                }
            }
            let rem = seg.trimmingCharacters(in: .whitespacesAndNewlines)
            if !rem.isEmpty {
                refined.append(SubChunk(text: rem, pauseSeconds: item.pauseSeconds))
            } else if !refined.isEmpty {
                let last = refined.removeLast()
                refined.append(SubChunk(text: last.text, pauseSeconds: item.pauseSeconds))
            }
        }

        // Merge tiny consecutive pieces (<= 14 chars) as long as combined <= maxChars.
        var merged: [SubChunk] = []
        for item in refined {
            if let last = merged.last,
               last.text.count + item.text.count <= maxChars,
               (last.text.count <= 14 || item.text.count <= 14) {
                merged[merged.count - 1] = SubChunk(
                    text: last.text + item.text,
                    pauseSeconds: item.pauseSeconds
                )
            } else {
                merged.append(item)
            }
        }
        return merged.isEmpty ? [SubChunk(text: trimmed, pauseSeconds: 0)] : merged
    }

    private func trimSilenceEdges(_ samples: [Float], keepLeading: Bool) -> ArraySlice<Float> {
        guard samples.count > 480 else { return samples[...] }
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
        return samples[start...end]
    }
}
