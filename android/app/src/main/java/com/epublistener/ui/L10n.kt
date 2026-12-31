package com.epublistener.ui

import uniffi.epub_core.AppLanguage
import java.util.Locale

class L10n(language: AppLanguage) {
    val isEn: Boolean = when (language) {
        AppLanguage.EN -> true
        AppLanguage.ZH -> false
        AppLanguage.SYSTEM -> !Locale.getDefault().language.lowercase().startsWith("zh")
    }

    fun t(zh: String, en: String): String = if (isEn) en else zh

    fun chaptersCount(count: Int): String =
        if (isEn) "$count ${if (count == 1) "chapter" else "chapters"}" else "$count 章"

    fun chapterSubtitle(author: String, chapters: Int): String {
        val ch = chaptersCount(chapters)
        return if (author.isBlank()) ch else "$author · $ch"
    }

    fun miniProgress(chapter: Int, totalChapters: Int, current: Int, total: Int): String {
        return if (totalChapters > 0) {
            if (isEn) "Ch $chapter/$totalChapters · $current/$total" else "第 $chapter/$totalChapters 章 · $current/$total 段"
        } else {
            if (isEn) "$current/$total" else "$current/$total 段"
        }
    }

    fun voiceName(id: String): String {
        if (!isEn) return voiceDisplayName(id)
        return when (id) {
            "zf_001" -> "Chinese Female 01"
            "zf_002" -> "Chinese Female 02"
            "zf_003" -> "Chinese Female 03"
            "zf_004" -> "Chinese Female 04"
            "zf_005" -> "Chinese Female 05"
            "zm_009" -> "Chinese Male 09"
            "zm_010" -> "Chinese Male 10"
            "zm_011" -> "Chinese Male 11"
            "af_maple" -> "English Female Maple"
            "af_sol" -> "English Female Sol"
            else -> id
        }
    }

    val previewSample: String
        get() = if (isEn) {
            "Slow down and listen to a book; let the voice carry your thoughts across the valley."
        } else {
            "静下来听一本书，时间会走得慢一些。微风吹过山谷，带来松针的清香。"
        }
}
