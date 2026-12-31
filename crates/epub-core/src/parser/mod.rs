pub mod epub;
pub mod html;
pub mod txt;

use std::fs;
use std::path::Path;

use crate::error::CoreError;
use crate::models::{Book, BookFormat, ChapterContent, ChapterSummary};

pub fn detect_format(path: &Path) -> Result<BookFormat, CoreError> {
    let ext = path
        .extension()
        .and_then(|s| s.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    match ext.as_str() {
        "epub" => Ok(BookFormat::Epub),
        "txt" | "md" => Ok(BookFormat::Txt),
        "html" | "htm" | "xhtml" => Ok(BookFormat::Html),
        other => Err(CoreError::UnsupportedFormat {
            detail: format!("暂不支持的电子书格式: .{other}（当前已支持 EPUB / TXT / HTML）"),
        }),
    }
}

pub fn parse_book(
    id: String,
    stored_path: &Path,
    format: BookFormat,
    imported_at_ms: i64,
) -> Result<Book, CoreError> {
    let fallback_title = stored_path
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("未命名书籍")
        .to_string();

    match format {
        BookFormat::Epub => {
            let meta = epub::parse_epub_metadata(stored_path)?;
            Ok(Book {
                id,
                title: meta.title,
                author: meta.author,
                file_path: stored_path.to_string_lossy().into_owned(),
                format,
                chapters: meta.chapters,
                imported_at_ms,
                has_cover: meta.has_cover,
            })
        }
        BookFormat::Txt => {
            let chapters = txt::parse_txt_summaries(stored_path)?;
            Ok(Book {
                id,
                title: fallback_title,
                author: String::new(),
                file_path: stored_path.to_string_lossy().into_owned(),
                format,
                chapters,
                imported_at_ms,
                has_cover: false,
            })
        }
        BookFormat::Html => Ok(Book {
            id,
            title: fallback_title,
            author: String::new(),
            file_path: stored_path.to_string_lossy().into_owned(),
            format,
            chapters: vec![ChapterSummary {
                index: 0,
                title: "正文".to_string(),
                href: "html-main".to_string(),
            }],
            imported_at_ms,
            has_cover: false,
        }),
    }
}

pub fn load_chapter(book: &Book, chapter_index: u32) -> Result<ChapterContent, CoreError> {
    let path = Path::new(&book.file_path);
    match book.format {
        BookFormat::Epub => epub::load_epub_chapter(path, &book.chapters, chapter_index),
        BookFormat::Txt => txt::load_txt_chapter(path, chapter_index),
        BookFormat::Html => {
            let bytes = fs::read(path)?;
            let raw = txt::decode_text_bytes(&bytes);
            let (blocks, sentences) = html::extract_blocks_from_html(&raw);
            Ok(ChapterContent {
                chapter_index: 0,
                title: book.title.clone(),
                blocks,
                sentences,
            })
        }
    }
}

pub fn extract_cover(book: &Book) -> Result<Option<Vec<u8>>, CoreError> {
    match book.format {
        BookFormat::Epub => epub::extract_epub_cover(Path::new(&book.file_path)),
        BookFormat::Txt | BookFormat::Html => Ok(None),
    }
}
