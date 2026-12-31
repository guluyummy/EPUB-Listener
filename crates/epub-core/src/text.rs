use regex::Regex;
use std::sync::OnceLock;

static NUMERIC_ENTITY_RE: OnceLock<Regex> = OnceLock::new();
static FORMULA_SPAN_RE: OnceLock<Regex> = OnceLock::new();
static FOOTNOTE_RE: OnceLock<Regex> = OnceLock::new();
static BR_TAG_RE: OnceLock<Regex> = OnceLock::new();
static HTML_TAG_RE: OnceLock<Regex> = OnceLock::new();
static PAGE_NUM_RE: OnceLock<Regex> = OnceLock::new();
static WHITESPACE_RE: OnceLock<Regex> = OnceLock::new();

fn numeric_entity_re() -> &'static Regex {
    NUMERIC_ENTITY_RE.get_or_init(|| Regex::new(r"&#(x[0-9a-fA-F]+|[0-9]+);").unwrap())
}

fn formula_span_re() -> &'static Regex {
    FORMULA_SPAN_RE.get_or_init(|| {
        Regex::new(r"\$\$[\s\S]+?\$\$|\\\[[\s\S]+?\\\]|\$[^$]+?\$|\\\([\s\S]+?\\\)").unwrap()
    })
}

fn footnote_re() -> &'static Regex {
    FOOTNOTE_RE.get_or_init(|| {
        Regex::new(r"\[[0-9]{1,3}\]|（注[0-9一二三四五六七八九十]+）|\(注[0-9]+\)").unwrap()
    })
}

fn br_tag_re() -> &'static Regex {
    BR_TAG_RE.get_or_init(|| Regex::new(r"(?i)<\s*br\s*/?\s*>").unwrap())
}

fn html_tag_re() -> &'static Regex {
    HTML_TAG_RE.get_or_init(|| Regex::new(r"<[^>]{1,200}>").unwrap())
}

fn page_num_re() -> &'static Regex {
    PAGE_NUM_RE.get_or_init(|| {
        Regex::new(r"^[-—–\s]*(?:第\s*[0-9]+\s*页|[Pp]age\s*[0-9]+|[0-9]{1,5})[-—–\s]*$").unwrap()
    })
}

fn whitespace_re() -> &'static Regex {
    WHITESPACE_RE.get_or_init(|| Regex::new(r"[\s\u{00A0}\u{3000}\u{200B}\u{FEFF}]+").unwrap())
}

const NAMED_ENTITIES: &[(&str, &str)] = &[
    ("&nbsp;", " "),
    ("&amp;", "&"),
    ("&lt;", "<"),
    ("&gt;", ">"),
    ("&quot;", "\""),
    ("&#39;", "'"),
    ("&apos;", "'"),
    ("&hellip;", "…"),
    ("&mdash;", "—"),
    ("&ndash;", "–"),
    ("&ldquo;", "“"),
    ("&rdquo;", "”"),
    ("&lsquo;", "‘"),
    ("&rsquo;", "’"),
];

pub fn clean_text(raw: &str) -> String {
    if raw.is_empty() {
        return String::new();
    }

    let mut text = raw.to_string();
    loop {
        let mut changed = false;
        for (entity, replacement) in NAMED_ENTITIES {
            if text.contains(entity) {
                text = text.replace(entity, replacement);
                changed = true;
            }
        }
        if !changed {
            break;
        }
    }

    // Decode numeric HTML entities.
    text = numeric_entity_re()
        .replace_all(&text, |caps: &regex::Captures| {
            let code = &caps[1];
            let parsed =
                if let Some(hex) = code.strip_prefix('x').or_else(|| code.strip_prefix('X')) {
                    u32::from_str_radix(hex, 16).ok()
                } else {
                    code.parse::<u32>().ok()
                };
            match parsed.and_then(char::from_u32) {
                Some(ch) if (ch as u32) >= 0x20 || ch == '\n' => ch.to_string(),
                _ => String::new(),
            }
        })
        .into_owned();

    // Protect LaTeX math spans before stripping footnotes & HTML tags.
    let mut protected: Vec<String> = Vec::new();
    if text.contains('$') || text.contains('\\') {
        text = formula_span_re()
            .replace_all(&text, |caps: &regex::Captures| {
                let idx = protected.len();
                let normalized = whitespace_re().replace_all(&caps[0], " ").into_owned();
                protected.push(normalized);
                format!("\u{E000}MATH{idx}\u{E001}")
            })
            .into_owned();
    }

    text = footnote_re().replace_all(&text, "").into_owned();
    text = br_tag_re().replace_all(&text, "\n").into_owned();
    text = html_tag_re().replace_all(&text, "").into_owned();

    for (idx, formula) in protected.iter().enumerate() {
        let placeholder = format!("\u{E000}MATH{idx}\u{E001}");
        text = text.replace(&placeholder, formula);
    }

    let kept: Vec<String> = text
        .lines()
        .map(str::trim)
        .filter(|line| !line.is_empty() && !page_num_re().is_match(line))
        .map(|line| whitespace_re().replace_all(line, " ").trim().to_string())
        .filter(|line| !line.is_empty())
        .collect();

    kept.join("\n")
}

/// Smart sentence splitter ported from EPUB Listener:
/// - Splits on end punctuation while keeping trailing quotes/brackets attached
/// - Merges very short sentences (< min_len)
/// - Soft-splits long sentences (> soft_len) near midpoint comma/semicolon
/// - Hard-splits sentences without soft punctuation (> max_len)
pub struct SentenceSplitter {
    pub min_len: usize,
    pub soft_len: usize,
    pub max_len: usize,
}

impl Default for SentenceSplitter {
    fn default() -> Self {
        // Cohesive paragraph-level synthesis chunks (~80–140 chars) that stay cleanly
        // inside a single Kokoro 510-phoneme pass for crisp pronunciation & smooth prosody.
        Self {
            min_len: 80,
            soft_len: 115,
            max_len: 140,
        }
    }
}

impl SentenceSplitter {
    pub fn split(&self, chapter_text: &str) -> Vec<String> {
        let trimmed = chapter_text.trim();
        if trimmed.is_empty() {
            return Vec::new();
        }

        let raw = split_by_end_punctuation(trimmed);
        let merged = self.merge_short(raw);
        let trigger = self.soft_len.min(self.max_len);

        let mut out = Vec::new();
        for s in merged {
            if char_count(&s) <= trigger {
                out.push(s);
            } else {
                self.split_long_into(&s, &mut out);
            }
        }
        out
    }

    fn merge_short(&self, raw: Vec<String>) -> Vec<String> {
        let mut merged: Vec<String> = Vec::new();
        let mut buf = String::new();

        for seg in raw {
            if buf.is_empty() {
                buf = seg;
                continue;
            }
            let combined_len = char_count(&buf) + char_count(&seg);
            if char_count(&buf) < self.min_len && combined_len <= self.max_len {
                if needs_space_between(&buf, &seg) {
                    buf.push(' ');
                }
                buf.push_str(&seg);
            } else {
                merged.push(std::mem::take(&mut buf));
                buf = seg;
            }
        }

        if !buf.is_empty() {
            if let Some(last) = merged.last_mut() {
                if char_count(&buf) < 10 && char_count(last) + char_count(&buf) <= self.max_len + 12
                {
                    if needs_space_between(last, &buf) {
                        last.push(' ');
                    }
                    last.push_str(&buf);
                    return merged;
                }
            }
            merged.push(buf);
        }
        merged
    }

    fn split_long_into(&self, text: &str, out: &mut Vec<String>) {
        let chars: Vec<char> = text.chars().collect();
        let len = chars.len();
        if len <= self.soft_len {
            out.push(text.to_string());
            return;
        }

        let mid = len / 2;
        let mut best_soft: Option<usize> = None;
        let mut best_dist = usize::MAX;
        for (idx, &ch) in chars.iter().enumerate() {
            if is_soft_punct(ch) && idx >= 10 && idx + 8 < len {
                let dist = idx.abs_diff(mid);
                if dist < best_dist {
                    best_dist = dist;
                    best_soft = Some(idx);
                }
            }
        }

        if let Some(idx) = best_soft {
            let cut = extend_closing_quotes(&chars, idx + 1);
            let left: String = chars[..cut].iter().collect();
            let right: String = chars[cut..].iter().collect();
            let left = left.trim();
            let right = right.trim();
            if !left.is_empty() && !right.is_empty() {
                self.split_long_into(left, out);
                self.split_long_into(right, out);
                return;
            }
        }

        if len <= self.max_len {
            out.push(text.to_string());
            return;
        }

        // Hard split near max_len (preferring whitespace for Latin text).
        let mut start = 0;
        while start < len {
            let end = (start + self.max_len).min(len);
            let mut cut = end;
            if end < len {
                for probe in (start + self.min_len..=end).rev() {
                    if chars[probe - 1].is_whitespace() {
                        cut = probe;
                        break;
                    }
                }
            }
            let piece: String = chars[start..cut].iter().collect();
            let trimmed = piece.trim();
            if !trimmed.is_empty() {
                out.push(trimmed.to_string());
            }
            start = cut;
        }
    }
}

fn split_by_end_punctuation(text: &str) -> Vec<String> {
    let mut result = Vec::new();
    for line in text.lines() {
        let chars: Vec<char> = line.trim().chars().collect();
        if chars.is_empty() {
            continue;
        }
        let mut start = 0;
        let mut i = 0;
        while i < chars.len() {
            if is_end_punct(chars[i]) {
                // Skip decimal numbers like 3.14 or abbreviations like Dr.
                if chars[i] == '.' {
                    let prev_digit = i > 0 && chars[i - 1].is_ascii_digit();
                    let next_digit = i + 1 < chars.len() && chars[i + 1].is_ascii_digit();
                    if prev_digit && next_digit {
                        i += 1;
                        continue;
                    }
                }
                let mut end = i + 1;
                while end < chars.len() && is_end_punct(chars[end]) {
                    end += 1;
                }
                end = extend_closing_quotes(&chars, end);
                let sentence: String = chars[start..end].iter().collect();
                let trimmed = sentence.trim();
                if !trimmed.is_empty() {
                    result.push(trimmed.to_string());
                }
                start = end;
                i = end;
            } else {
                i += 1;
            }
        }
        if start < chars.len() {
            let tail: String = chars[start..].iter().collect();
            let trimmed = tail.trim();
            if !trimmed.is_empty() {
                result.push(trimmed.to_string());
            }
        }
    }
    result
}

fn is_end_punct(c: char) -> bool {
    matches!(c, '。' | '！' | '？' | '!' | '?' | '.' | '…')
}

fn is_soft_punct(c: char) -> bool {
    matches!(c, '，' | '；' | '：' | '、' | ',' | ';' | ':' | '—')
}

fn is_closing_quote(c: char) -> bool {
    matches!(c, '”' | '’' | '」' | '』' | '》' | '）' | '"' | '\'' | ')')
}

fn extend_closing_quotes(chars: &[char], mut idx: usize) -> usize {
    while idx < chars.len() && is_closing_quote(chars[idx]) {
        idx += 1;
    }
    idx
}

fn char_count(s: &str) -> usize {
    s.chars().count()
}

fn needs_space_between(left: &str, right: &str) -> bool {
    let last_ascii = left
        .chars()
        .last()
        .is_some_and(|c| c.is_ascii_alphanumeric() || c == '.');
    let first_ascii = right
        .chars()
        .next()
        .is_some_and(|c| c.is_ascii_alphanumeric());
    last_ascii && first_ascii
}
