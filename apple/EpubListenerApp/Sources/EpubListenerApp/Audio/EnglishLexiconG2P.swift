import Foundation

/// Lightweight US-English word-to-IPA converter backed by Kokoro v1.1's `lexicon-us-en.txt`
/// with camelCase splitting, acronym spelling, inflection fallbacks, and a rule-based G2P
/// fallback so NO English word is ever skipped or passed as raw unmapped ASCII.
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

    private static let forceSpellAcronyms: Set<String> = [
        "ai", "it", "us", "uk", "eu", "pe", "pb", "ps", "ev", "roe", "roa", "roic",
        "wacc", "dcf", "ipo", "etf", "gdp", "cpi", "ppi", "ceo", "cfo", "cto", "coo",
        "api", "sdk", "cpu", "gpu", "npu", "llm", "gpt", "pdf", "epub", "url", "http",
        "sql", "app", "mba", "cfa", "esg", "gaap", "ebitda", "ebit", "irr", "npv",
        "vc", "lp", "gp", "ma", "rd", "pr", "hr", "qa", "ui", "ux", "os", "ios",
    ]

    /// Pre-load the US-English lexicon in the background so the first English word has zero disk-parse stall.
    func preload() {
        _ = loadLexiconIfNeeded()
    }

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
                    let compact = rawPhonemes
                        .filter { $0 != " " && $0 != "\r" }
                        .replacingOccurrences(of: "ɾ", with: "T")
                    if !word.isEmpty && !compact.isEmpty && map[word] == nil {
                        map[word] = compact
                    }
                }
            }
        }
        self.lexicon = map
        return map
    }

    /// Normalize fullwidth Latin letters, curly apostrophes, and accented Latin letters
    /// so every English word in EPUBs is recognized and never silently dropped.
    private func normalizeLatinText(_ text: String) -> String {
        var out = ""
        out.reserveCapacity(text.count)
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if v >= 0xFF21 && v <= 0xFF3A { // Fullwidth A-Z
                out.unicodeScalars.append(UnicodeScalar(v - 0xFEE0)!)
            } else if v >= 0xFF41 && v <= 0xFF5A { // Fullwidth a-z
                out.unicodeScalars.append(UnicodeScalar(v - 0xFEE0)!)
            } else if v == 0x2019 || v == 0x2018 || v == 0xFF07 { // Curly / fullwidth apostrophe
                out.append("'")
            } else if v >= 0x00C0 && v <= 0x024F { // Accented Latin (e.g. café -> cafe)
                let folded = String(scalar).folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US"))
                out.append(folded)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }

    /// Replace all English words with exact Kokoro IPA equivalents while preserving Chinese text & punctuation.
    func phonemizeEnglishWords(in rawText: String) -> String {
        let text = normalizeLatinText(rawText)
        guard text.unicodeScalars.contains(where: { ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122) }) else {
            return rawText
        }

        let dict = loadLexiconIfNeeded()

        let chars = Array(text)
        var out = ""
        out.reserveCapacity(text.count + 48)

        var i = 0
        while i < chars.count {
            if isAsciiLetter(chars[i]) {
                let start = i
                i += 1
                while i < chars.count && (isAsciiLetter(chars[i]) || (chars[i] == "'" && i + 1 < chars.count && isAsciiLetter(chars[i + 1]))) {
                    i += 1
                }
                let rawWord = String(chars[start..<i])
                let ipa = phonemizeToken(rawWord, dict: dict)

                if let prev = out.last, !prev.isWhitespace && !isPunctuation(prev) {
                    out.append(" ")
                }
                out.append(ipa)
                if i < chars.count && !chars[i].isWhitespace && !isPunctuation(chars[i]) {
                    out.append(" ")
                }
            } else if (chars[i] == "/" || chars[i] == "-") && i > 0 && i + 1 < chars.count && isAsciiLetter(chars[i - 1]) && isAsciiLetter(chars[i + 1]) {
                out.append(" ")
                i += 1
            } else if chars[i] == "&" && i > 0 && i + 1 < chars.count && isAsciiLetter(chars[i - 1]) && isAsciiLetter(chars[i + 1]) {
                out.append(" ænd ")
                i += 1
            } else {
                out.append(chars[i])
                i += 1
            }
        }
        return out
    }

    private func phonemizeToken(_ word: String, dict: [String: String]) -> String {
        let lower = word.lowercased()

        // 1. All-caps acronym in forceSpellAcronyms (e.g. US, IT, ROE, PE, AI, EBITDA, DCF).
        let isAllCaps = word.count >= 2 && word.count <= 8 && word.allSatisfy { $0.isASCII && $0.isUppercase }
        if isAllCaps && Self.forceSpellAcronyms.contains(lower) {
            return spellAcronym(lower)
        }

        // 2. Direct lexicon hit.
        if let hit = dict[lower] {
            return hit
        }

        // 3. Any other short all-caps acronym (e.g. CAGR, FCF, NYSE, FOMC).
        if isAllCaps {
            return spellAcronym(lower)
        }

        // 4. Split camelCase / PascalCase compounds (e.g. ChatGPT, MacBook, iPhone, OpenAI).
        let parts = splitCamelCase(word)
        if parts.count > 1 {
            return parts.map { lookupSingle($0, dict: dict) }.joined(separator: " ")
        }

        return lookupSingle(word, dict: dict)
    }

    private func lookupSingle(_ word: String, dict: [String: String]) -> String {
        let lower = word.lowercased()
        if let hit = dict[lower] { return hit }

        let isAllCaps = word.count >= 2 && word.count <= 8 && word.allSatisfy { $0.isASCII && $0.isUppercase }
        if isAllCaps { return spellAcronym(lower) }

        if word.count == 1, let ch = lower.first, let ipa = Self.letterIPA[ch] {
            return ipa
        }

        // Inflection fallbacks
        if lower.hasSuffix("'s") {
            let stem = String(lower.dropLast(2))
            if let hit = dict[stem] { return hit + "z" }
        }
        if lower.hasSuffix("ies") && lower.count > 4 {
            let stem = String(lower.dropLast(3)) + "y"
            if let hit = dict[stem] { return hit + "z" }
        }
        if lower.hasSuffix("es") && lower.count > 3 {
            let stem = String(lower.dropLast(2))
            if let hit = dict[stem] { return hit + "ɪz" }
        }
        if lower.hasSuffix("s") && lower.count > 2 {
            let stem = String(lower.dropLast())
            if let hit = dict[stem] { return hit + "z" }
        }
        if lower.hasSuffix("ed") && lower.count > 3 {
            let stem = String(lower.dropLast(2))
            if let hit = dict[stem] { return hit + "d" }
            if let hit = dict[stem + "e"] { return hit + "d" }
        }
        if lower.hasSuffix("ing") && lower.count > 4 {
            let stem = String(lower.dropLast(3))
            if let hit = dict[stem] { return hit + "ɪŋ" }
            if let hit = dict[stem + "e"] { return hit + "ɪŋ" }
        }
        if lower.hasSuffix("ly") && lower.count > 4 {
            let stem = String(lower.dropLast(2))
            if let hit = dict[stem] { return hit + "li" }
        }

        // Rule-based English grapheme-to-IPA fallback for OOV proper nouns & technical terms
        // (e.g. Damodaran, Buffett, Sideloadly) — guarantees valid Kokoro IPA output.
        return ruleBasedEnglishIPA(lower)
    }

    private func splitCamelCase(_ word: String) -> [String] {
        let chars = Array(word)
        guard chars.count >= 2 else { return [word] }
        var parts: [String] = []
        var cur = String(chars[0])
        for i in 1..<chars.count {
            let prev = chars[i - 1]
            let ch = chars[i]
            let nextIsLower = (i + 1 < chars.count) && chars[i + 1].isLowercase
            let splitHere = (prev.isLowercase && ch.isUppercase)
                || (prev.isUppercase && ch.isUppercase && nextIsLower)
            if splitHere {
                parts.append(cur)
                cur = String(ch)
            } else {
                cur.append(ch)
            }
        }
        if !cur.isEmpty { parts.append(cur) }
        return parts
    }

    private func ruleBasedEnglishIPA(_ lower: String) -> String {
        let chars = Array(lower)
        var out = "ˈ"
        var i = 0
        while i < chars.count {
            let rem = chars.count - i
            if rem >= 4 && String(chars[i..<(i + 4)]) == "tion" {
                out.append("ʃən"); i += 4; continue
            }
            if rem >= 4 && String(chars[i..<(i + 4)]) == "sion" {
                out.append("ʒən"); i += 4; continue
            }
            if rem >= 2 {
                let pair = String(chars[i..<(i + 2)])
                switch pair {
                case "sh": out.append("ʃ"); i += 2; continue
                case "ch": out.append("ʧ"); i += 2; continue
                case "th": out.append("θ"); i += 2; continue
                case "ph": out.append("f"); i += 2; continue
                case "ng": out.append("ŋ"); i += 2; continue
                case "ck": out.append("k"); i += 2; continue
                case "qu": out.append("kw"); i += 2; continue
                case "ee", "ea": out.append("i"); i += 2; continue
                case "oo": out.append("u"); i += 2; continue
                case "ou", "ow": out.append("W"); i += 2; continue
                case "oi", "oy": out.append("Y"); i += 2; continue
                case "ai", "ay": out.append("A"); i += 2; continue
                case "ar": out.append("ɑɹ"); i += 2; continue
                case "er", "ir", "ur": out.append("ɜɹ"); i += 2; continue
                case "or": out.append("ɔɹ"); i += 2; continue
                default: break
                }
            }
            switch chars[i] {
            case "a": out.append("æ")
            case "b": out.append("b")
            case "c":
                let next = i + 1 < chars.count ? chars[i + 1] : " "
                out.append((next == "e" || next == "i" || next == "y") ? "s" : "k")
            case "d": out.append("d")
            case "e":
                if i == chars.count - 1 && chars.count > 2 {
                    // silent trailing 'e'
                } else {
                    out.append("ɛ")
                }
            case "f": out.append("f")
            case "g": out.append("ɡ")
            case "h": out.append("h")
            case "i": out.append("ɪ")
            case "j": out.append("ʤ")
            case "k": out.append("k")
            case "l": out.append("l")
            case "m": out.append("m")
            case "n": out.append("n")
            case "o": out.append("O")
            case "p": out.append("p")
            case "q": out.append("k")
            case "r": out.append("ɹ")
            case "s": out.append("s")
            case "t": out.append("t")
            case "u": out.append("ʌ")
            case "v": out.append("v")
            case "w": out.append("w")
            case "x": out.append("ks")
            case "y": out.append(i == 0 ? "j" : "i")
            case "z": out.append("z")
            default: break
            }
            i += 1
        }
        return out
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
