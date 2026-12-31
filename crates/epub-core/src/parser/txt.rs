use encoding_rs::{GB18030, UTF_16BE, UTF_16LE};
use regex::Regex;
use std::fs;
use std::path::Path;
use std::sync::OnceLock;

use crate::error::CoreError;
use crate::models::{BlockKind, ChapterBlock, ChapterContent, ChapterSummary};
use crate::text::{clean_text, SentenceSplitter};

static CHAPTER_HEADING_RE: OnceLock<Regex> = OnceLock::new();

fn chapter_heading_re() -> &'static Regex {
    CHAPTER_HEADING_RE.get_or_init(|| {
        Regex::new(
            r"^(?:第[0-9零一二三四五六七八九十百千万两]+[章回节卷部集篇](?:\s+.*)?|Chapter\s+[0-9IVXivx]+(?:[:.\s]+.*)?|序言|序章|楔子|前言|引子|尾声|番外(?:\s+.*)?)$",
        )
        .unwrap()
    })
}

pub fn decode_text_bytes(bytes: &[u8]) -> String {
    if bytes.starts_with(&[0xEF, 0xBB, 0xBF]) {
        return String::from_utf8_lossy(&bytes[3..]).into_owned();
    }
    if bytes.starts_with(&[0xFF, 0xFE]) {
        let (cow, _, _) = UTF_16LE.decode(&bytes[2..]);
        return cow.into_owned();
    }
    if bytes.starts_with(&[0xFE, 0xFF]) {
        let (cow, _, _) = UTF_16BE.decode(&bytes[2..]);
        return cow.into_owned();
    }
    if let Ok(utf8) = std::str::from_utf8(bytes) {
        return utf8.to_string();
    }
    let (gb, _, _) = GB18030.decode(bytes);
    gb.into_owned()
}

struct TxtChapter {
    title: String,
    body: String,
}

fn split_txt_into_chapters(full_text: &str) -> Vec<TxtChapter> {
    let re = chapter_heading_re();
    let mut chapters: Vec<TxtChapter> = Vec::new();
    let mut current_title = String::new();
    let mut current_lines: Vec<String> = Vec::new();

    for raw_line in full_text.lines() {
        let trimmed = raw_line.trim();
        if trimmed.is_empty() {
            continue;
        }
        if trimmed.chars().count() <= 48 && re.is_match(trimmed) {
            if !current_lines.is_empty() {
                let title = if current_title.is_empty() {
                    "前言".to_string()
                } else {
                    current_title.clone()
                };
                chapters.push(TxtChapter {
                    title,
                    body: current_lines.join("\n"),
                });
                current_lines.clear();
            }
            current_title = trimmed.to_string();
        } else {
            current_lines.push(trimmed.to_string());
        }
    }

    if !current_lines.is_empty() {
        let title = if current_title.is_empty() {
            "正文".to_string()
        } else {
            current_title
        };
        chapters.push(TxtChapter {
            title,
            body: current_lines.join("\n"),
        });
    }

    if chapters.is_empty() {
        return vec![TxtChapter {
            title: "正文".to_string(),
            body: full_text.trim().to_string(),
        }];
    }

    // If a TXT has no chapter headings and is very long, split into ~8000-char segments for fast loading.
    if chapters.len() == 1 && chapters[0].body.chars().count() > 10_000 {
        let paragraphs: Vec<&str> = chapters[0].body.lines().collect();
        let mut chunked = Vec::new();
        let mut buf = Vec::new();
        let mut chars = 0usize;
        for p in paragraphs {
            let len = p.chars().count();
            if chars + len > 8000 && !buf.is_empty() {
                let idx = chunked.len() + 1;
                chunked.push(TxtChapter {
                    title: format!("第 {idx} 部分"),
                    body: buf.join("\n"),
                });
                buf.clear();
                chars = 0;
            }
            buf.push(p);
            chars += len;
        }
        if !buf.is_empty() {
            let idx = chunked.len() + 1;
            chunked.push(TxtChapter {
                title: format!("第 {idx} 部分"),
                body: buf.join("\n"),
            });
        }
        return chunked;
    }

    chapters
}

pub fn parse_txt_summaries(path: &Path) -> Result<Vec<ChapterSummary>, CoreError> {
    let bytes = fs::read(path)?;
    let text = decode_text_bytes(&bytes);
    let chapters = split_txt_into_chapters(&text);
    Ok(chapters
        .into_iter()
        .enumerate()
        .map(|(i, c)| ChapterSummary {
            index: i as u32,
            title: c.title,
            href: format!("txt-chapter-{i}"),
        })
        .collect())
}

pub fn load_txt_chapter(path: &Path, chapter_index: u32) -> Result<ChapterContent, CoreError> {
    let bytes = fs::read(path)?;
    let text = decode_text_bytes(&bytes);
    let chapters = split_txt_into_chapters(&text);
    let chap = chapters
        .get(chapter_index as usize)
        .ok_or_else(|| CoreError::NotFound {
            detail: format!("Chapter index {chapter_index} out of range"),
        })?;

    let splitter = SentenceSplitter::default();
    let mut blocks = Vec::new();
    let mut sentences = Vec::new();

    for raw_para in chap.body.lines() {
        let cleaned = clean_text(raw_para);
        if cleaned.is_empty() {
            continue;
        }
        let s = splitter.split(&cleaned);
        let para_sentences = if s.is_empty() {
            vec![cleaned.clone()]
        } else {
            s
        };
        let start = sentences.len() as u32;
        sentences.extend(para_sentences.iter().cloned());
        blocks.push(ChapterBlock {
            kind: BlockKind::Paragraph,
            text: cleaned,
            sentences: para_sentences,
            start_sentence_index: start,
        });
    }

    Ok(ChapterContent {
        chapter_index,
        title: chap.title.clone(),
        blocks,
        sentences,
    })
}
