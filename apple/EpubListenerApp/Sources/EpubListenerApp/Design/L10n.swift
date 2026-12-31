import EpubCoreBindings
import Foundation

/// Lightweight bilingual (Chinese / English) localization helper shared across iOS & macOS views.
struct L10n {
    let isEn: Bool

    init(_ language: AppLanguage) {
        switch language {
        case .en:
            self.isEn = true
        case .zh:
            self.isEn = false
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "zh"
            self.isEn = !preferred.hasPrefix("zh")
        }
    }

    func t(_ zh: String, _ en: String) -> String {
        isEn ? en : zh
    }

    func chaptersCount(_ count: Int) -> String {
        isEn ? "\(count) \(count == 1 ? "chapter" : "chapters")" : "\(count) 章"
    }

    func chapterSubtitle(author: String, chapters: Int) -> String {
        let trimmed = author.trimmingCharacters(in: .whitespacesAndNewlines)
        let ch = chaptersCount(chapters)
        return trimmed.isEmpty ? ch : "\(trimmed) · \(ch)"
    }

    func miniProgress(chapter: Int, totalChapters: Int, current: Int, total: Int) -> String {
        if totalChapters > 0 {
            return isEn
                ? "Ch \(chapter)/\(totalChapters) · \(current)/\(total)"
                : "第 \(chapter)/\(totalChapters) 章 · \(current)/\(total) 段"
        }
        return isEn ? "\(current)/\(total)" : "\(current)/\(total) 段"
    }

    func voiceName(_ id: String) -> String {
        if isEn {
            switch id {
            case "zf_001": return "Chinese Female 01"
            case "zf_002": return "Chinese Female 02"
            case "zf_003": return "Chinese Female 03"
            case "zf_004": return "Chinese Female 04"
            case "zf_005": return "Chinese Female 05"
            case "zm_009": return "Chinese Male 09"
            case "zm_010": return "Chinese Male 10"
            case "zm_011": return "Chinese Male 11"
            case "af_maple": return "English Female Maple"
            case "af_sol": return "English Female Sol"
            default: return id
            }
        }
        return VoiceLabel.displayName(id)
    }

    var previewSample: String {
        isEn
            ? "Slow down and listen to a book; let the voice carry your thoughts across the valley."
            : "静下来听一本书，时间会走得慢一些。微风吹过山谷，带来松针的清香。"
    }
}
