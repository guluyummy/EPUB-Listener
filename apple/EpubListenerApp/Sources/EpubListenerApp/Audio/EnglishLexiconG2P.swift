import Foundation

/// Lightweight US-English word-to-IPA converter backed by Kokoro v1.1's `lexicon-us-en.txt`.
/// Converts English words inside Chinese or pure-English sentences into exact Kokoro IPA
/// tokens so the bundled `ANE-zh` CoreML model natively speaks Chinese & English in one voice.
final class EnglishLexiconG2P: @unchecked Sendable {
    private var lexicon: [String: String]?

    private static let letterIPA: [Character: String] = [
        "a": "ˈA", "b": "bˈi", "c": "sˈi", "d": "dˈi", "e": "ˈi",
        "f": "ˈɛf", "g": "ʤˈi", "h": "ˈAʧ", "i": "ˈI", "j": "ʤˈA",
        "k": "kˈA", "l": "ˈɛl", "m": "ˈɛm", "n": "ˈɛn", "o": "ˈO",
        "p": "pˈi", "q": "kjˈu", "r": "ˈɑɹ", "s": "ˈɛs", "t": "tˈi",
        "u": "jˈu", "v": "vˈi", "w": "dˈʌbəljˌu", "x": "ˈɛks", "y": "wˈI",
        "z": "zˈi",
    ]

    private func loadLexiconIfNeeded() -> [String: String] {
        if let lexicon { return lexicon }
        var map: [String: String] = [:]
        map.reserveCapacity(120_000)

        if let resURL = Bundle.main.resourceURL {
            let url = resURL.appendingPathComponent("KokoroModels/lexicon-us-en.txt")
            if let content = try? String(contentsOf: url, encoding: .utf8) {
                content.enumerateLines { line, _ in
                    guard let spaceIdx = line.firstIndex(of: " ") else { return }
                    let word = String(line[..<spaceIdx]).lowercased()
                    let rawPhonemes = line[line.index(after: spaceIdx)...]
                    // Strip internal phoneme spaces so KokoroAneVocab maps each IPA scalar cleanly.
                    let compact = rawPhonemes.filter { $0 != " " && $0 != "\r" }
                    if !word.isEmpty && !compact.isEmpty && map[word] == nil {
                        map[word] = String(compact)
                    }
                }
            }
        }
        self.lexicon = map
        return map
    }

    /// Replace English words with their Kokoro IPA equivalents while preserving Chinese text & punctuation.
    func phonemizeEnglishWords(in text: String) -> String {
        guard text.unicodeScalars.contains(where: { ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) }) else {
            return text
        }

        let dict = loadLexiconIfNeeded()
        guard !dict.isEmpty else { return text }

        let chars = Array(text)
        var out = ""
        out.reserveCapacity(text.count + 32)

        var i = 0
        while i < chars.count {
            if isAsciiLetter(chars[i]) {
                let start = i
                i += 1
                while i < chars.count && (isAsciiLetter(chars[i]) || (chars[i] == "'" && i + 1 < chars.count && isAsciiLetter(chars[i + 1]))) {
                    i += 1
                }
                let word = String(chars[start..<i])
                let ipa = lookup(word: word, dict: dict)

                if let prev = out.last, !prev.isWhitespace && !isPunctuation(prev) {
                    out.append(" ")
                }
                out.append(ipa)
                if i < chars.count && !chars[i].isWhitespace && !isPunctuation(chars[i]) {
                    out.append(" ")
                }
            } else {
                out.append(chars[i])
                i += 1
            }
        }
        return out
    }

    private func lookup(word: String, dict: [String: String]) -> String {
        let lower = word.lowercased()

        // Spell out short all-caps acronyms (e.g. AI, API, CPU, GPU, TTS) unless common words like "I" / "A".
        let isAllCaps = word.count >= 2 && word.count <= 5 && word.allSatisfy { $0.isASCII && $0.isUppercase }
        if isAllCaps, dict[lower] == nil {
            return spellAcronym(lower)
        }

        if let hit = dict[lower] {
            return hit
        }

        // Common English inflection fallbacks (possessives, plurals, past tense).
        if lower.hasSuffix("'s") {
            let stem = String(lower.dropLast(2))
            if let hit = dict[stem] { return hit + "z" }
        }
        if lower.hasSuffix("s") && lower.count > 2 {
            let stem = String(lower.dropLast())
            if let hit = dict[stem] { return hit + "z" }
        }
        if lower.hasSuffix("ed") && lower.count > 3 {
            let stem = String(lower.dropLast(2))
            if let hit = dict[stem] { return hit + "d" }
        }
        if lower.hasSuffix("ing") && lower.count > 4 {
            let stem = String(lower.dropLast(3))
            if let hit = dict[stem] { return hit + "ɪŋ" }
        }

        if word.count <= 5 {
            return spellAcronym(lower)
        }
        return lower
    }

    private func spellAcronym(_ lower: String) -> String {
        lower.compactMap { Self.letterIPA[$0] }.joined(separator: " ")
    }

    private func isAsciiLetter(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first, ch.unicodeScalars.count == 1 else { return false }
        return (scalar.value >= 65 && scalar.value <= 90) || (scalar.value >= 97 && scalar.value <= 122)
    }

    private func isPunctuation(_ ch: Character) -> Bool {
        ch.isPunctuation || ch == "，" || ch == "。" || ch == "！" || ch == "？" || ch == "、" || ch == "；" || ch == "："
    }
}
