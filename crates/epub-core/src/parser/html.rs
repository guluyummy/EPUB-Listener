use quick_xml::events::Event;
use quick_xml::Reader;

use crate::models::{BlockKind, ChapterBlock};
use crate::text::{clean_text, SentenceSplitter};

/// Extract structured blocks (`Heading` / `Quote` / `Paragraph`) and flat sentences from XHTML/HTML.
pub fn extract_blocks_from_html(html: &str) -> (Vec<ChapterBlock>, Vec<String>) {
    let mut reader = Reader::from_str(html);
    reader.config_mut().trim_text(false);
    reader.config_mut().check_end_names = false;

    let mut raw_blocks: Vec<(BlockKind, String)> = Vec::new();
    let mut current_kind = BlockKind::Paragraph;
    let mut current_text = String::new();
    let mut skip_depth: usize = 0;

    let flush = |kind: BlockKind, buf: &mut String, out: &mut Vec<(BlockKind, String)>| {
        let cleaned = clean_text(buf);
        buf.clear();
        if !cleaned.is_empty() {
            for para in cleaned.lines() {
                let p = para.trim();
                if !p.is_empty() {
                    out.push((kind, p.to_string()));
                }
            }
        }
    };

    loop {
        match reader.read_event() {
            Ok(Event::Start(ref e)) => {
                let tag = String::from_utf8_lossy(e.local_name().as_ref()).to_ascii_lowercase();
                if matches!(
                    tag.as_str(),
                    "script" | "style" | "head" | "title" | "svg" | "noscript"
                ) {
                    skip_depth += 1;
                    continue;
                }
                if skip_depth > 0 {
                    continue;
                }
                if is_heading(&tag) {
                    flush(current_kind, &mut current_text, &mut raw_blocks);
                    current_kind = BlockKind::Heading;
                } else if tag == "blockquote" {
                    flush(current_kind, &mut current_text, &mut raw_blocks);
                    current_kind = BlockKind::Quote;
                } else if is_block_tag(&tag) {
                    flush(current_kind, &mut current_text, &mut raw_blocks);
                    current_kind = BlockKind::Paragraph;
                }
            }
            Ok(Event::Empty(ref e)) => {
                if skip_depth > 0 {
                    continue;
                }
                let tag = String::from_utf8_lossy(e.local_name().as_ref()).to_ascii_lowercase();
                if tag == "br" {
                    current_text.push('\n');
                }
            }
            Ok(Event::End(ref e)) => {
                let tag = String::from_utf8_lossy(e.local_name().as_ref()).to_ascii_lowercase();
                if matches!(
                    tag.as_str(),
                    "script" | "style" | "head" | "title" | "svg" | "noscript"
                ) {
                    skip_depth = skip_depth.saturating_sub(1);
                    continue;
                }
                if skip_depth > 0 {
                    continue;
                }
                if is_heading(&tag) || tag == "blockquote" || is_block_tag(&tag) {
                    flush(current_kind, &mut current_text, &mut raw_blocks);
                    current_kind = BlockKind::Paragraph;
                }
            }
            Ok(Event::Text(e)) => {
                if skip_depth > 0 {
                    continue;
                }
                let decoded = e
                    .unescape()
                    .map(|cow| cow.into_owned())
                    .unwrap_or_else(|_| String::from_utf8_lossy(e.as_ref()).into_owned());
                current_text.push_str(&decoded);
            }
            Ok(Event::CData(e)) => {
                if skip_depth == 0 {
                    current_text.push_str(&String::from_utf8_lossy(e.as_ref()));
                }
            }
            Ok(Event::Eof) => break,
            Err(_) => {
                // Fallback: strip tags directly on malformed HTML so parsing never fails abruptly.
                raw_blocks.clear();
                let cleaned = clean_text(html);
                for line in cleaned.lines() {
                    let trimmed = line.trim();
                    if !trimmed.is_empty() {
                        raw_blocks.push((BlockKind::Paragraph, trimmed.to_string()));
                    }
                }
                break;
            }
            _ => {}
        }
    }

    flush(current_kind, &mut current_text, &mut raw_blocks);

    let splitter = SentenceSplitter::default();
    let mut blocks = Vec::new();
    let mut all_sentences = Vec::new();

    for (kind, text) in raw_blocks {
        let sentences = if kind == BlockKind::Heading {
            vec![text.clone()]
        } else {
            let s = splitter.split(&text);
            if s.is_empty() {
                vec![text.clone()]
            } else {
                s
            }
        };
        let start_sentence_index = all_sentences.len() as u32;
        all_sentences.extend(sentences.iter().cloned());
        blocks.push(ChapterBlock {
            kind,
            text,
            sentences,
            start_sentence_index,
        });
    }

    (blocks, all_sentences)
}

fn is_heading(tag: &str) -> bool {
    matches!(tag, "h1" | "h2" | "h3" | "h4" | "h5" | "h6")
}

fn is_block_tag(tag: &str) -> bool {
    matches!(
        tag,
        "p" | "div"
            | "li"
            | "section"
            | "article"
            | "header"
            | "footer"
            | "pre"
            | "tr"
            | "dd"
            | "dt"
    )
}
