use quick_xml::events::Event;
use quick_xml::Reader;
use std::collections::HashMap;
use std::fs::File;
use std::io::Read;
use std::path::Path;
use zip::ZipArchive;

use crate::error::CoreError;
use crate::models::{ChapterContent, ChapterSummary};
use crate::parser::html::extract_blocks_from_html;

pub struct EpubMetadata {
    pub title: String,
    pub author: String,
    pub chapters: Vec<ChapterSummary>,
    pub has_cover: bool,
}

struct OpfManifestItem {
    href: String,
    media_type: String,
    properties: String,
}

struct OpfInfo {
    title: String,
    author: String,
    opf_dir: String,
    manifest: HashMap<String, OpfManifestItem>,
    spine_ids: Vec<String>,
    cover_id: Option<String>,
    ncx_id: Option<String>,
}

pub fn parse_epub_metadata(path: &Path) -> Result<EpubMetadata, CoreError> {
    let file = File::open(path)?;
    let mut archive = ZipArchive::new(file)?;
    let opf_path = find_opf_path(&mut archive)?;
    let opf_xml = read_zip_string(&mut archive, &opf_path)?;
    let opf = parse_opf(&opf_path, &opf_xml)?;

    let toc_titles = load_toc_titles(&mut archive, &opf);
    let mut chapters = Vec::new();
    for idref in &opf.spine_ids {
        let Some(item) = opf.manifest.get(idref) else {
            continue;
        };
        if !item.media_type.contains("html") && !item.media_type.contains("xml") {
            continue;
        }
        let full_href = resolve_path(&opf.opf_dir, &item.href);
        let title = toc_titles
            .get(&full_href)
            .or_else(|| toc_titles.get(&item.href))
            .cloned()
            .unwrap_or_else(|| format!("第 {} 章", chapters.len() + 1));
        chapters.push(ChapterSummary {
            index: chapters.len() as u32,
            title,
            href: full_href,
        });
    }

    let has_cover = resolve_cover_href(&opf).is_some();
    let fallback_title = path
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("未命名书籍")
        .to_string();

    Ok(EpubMetadata {
        title: if opf.title.trim().is_empty() {
            fallback_title
        } else {
            opf.title
        },
        author: opf.author,
        chapters,
        has_cover,
    })
}

pub fn load_epub_chapter(
    path: &Path,
    chapters: &[ChapterSummary],
    chapter_index: u32,
) -> Result<ChapterContent, CoreError> {
    let summary = chapters
        .get(chapter_index as usize)
        .ok_or_else(|| CoreError::NotFound {
            detail: format!("Chapter index {chapter_index} not found"),
        })?;
    let file = File::open(path)?;
    let mut archive = ZipArchive::new(file)?;
    let html = read_zip_string(&mut archive, &summary.href)?;
    let (blocks, sentences) = extract_blocks_from_html(&html);

    Ok(ChapterContent {
        chapter_index,
        title: summary.title.clone(),
        blocks,
        sentences,
    })
}

pub fn extract_epub_cover(path: &Path) -> Result<Option<Vec<u8>>, CoreError> {
    let file = File::open(path)?;
    let mut archive = ZipArchive::new(file)?;
    let opf_path = find_opf_path(&mut archive)?;
    let opf_xml = read_zip_string(&mut archive, &opf_path)?;
    let opf = parse_opf(&opf_path, &opf_xml)?;
    let Some(cover_href) = resolve_cover_href(&opf) else {
        return Ok(None);
    };
    match read_zip_bytes(&mut archive, &cover_href) {
        Ok(bytes) => Ok(Some(bytes)),
        Err(_) => Ok(None),
    }
}

fn resolve_cover_href(opf: &OpfInfo) -> Option<String> {
    for item in opf.manifest.values() {
        if item
            .properties
            .split_whitespace()
            .any(|p| p == "cover-image")
        {
            return Some(resolve_path(&opf.opf_dir, &item.href));
        }
    }
    if let Some(id) = &opf.cover_id {
        if let Some(item) = opf.manifest.get(id) {
            if item.media_type.starts_with("image/") {
                return Some(resolve_path(&opf.opf_dir, &item.href));
            }
        }
    }
    for (id, item) in &opf.manifest {
        if item.media_type.starts_with("image/")
            && (id.to_ascii_lowercase().contains("cover")
                || item.href.to_ascii_lowercase().contains("cover"))
        {
            return Some(resolve_path(&opf.opf_dir, &item.href));
        }
    }
    None
}

fn find_opf_path(archive: &mut ZipArchive<File>) -> Result<String, CoreError> {
    if let Ok(container_xml) = read_zip_string(archive, "META-INF/container.xml") {
        let mut reader = Reader::from_str(&container_xml);
        reader.config_mut().trim_text(true);
        loop {
            match reader.read_event() {
                Ok(Event::Start(ref e)) | Ok(Event::Empty(ref e)) => {
                    let name =
                        String::from_utf8_lossy(e.local_name().as_ref()).to_ascii_lowercase();
                    if name == "rootfile" {
                        if let Some(val) = attr_value(e, b"full-path") {
                            let normalized = val.replace('\\', "/");
                            if !normalized.is_empty() {
                                return Ok(normalized);
                            }
                        }
                    }
                }
                Ok(Event::Eof) => break,
                Err(e) => {
                    return Err(CoreError::Parse {
                        detail: format!("Failed to parse container.xml: {e}"),
                    });
                }
                _ => {}
            }
        }
    }

    for i in 0..archive.len() {
        let entry = archive.by_index(i)?;
        if entry.name().to_ascii_lowercase().ends_with(".opf") {
            return Ok(entry.name().to_string());
        }
    }

    Err(CoreError::Parse {
        detail: "EPUB missing OPF package document".to_string(),
    })
}

fn parse_opf(opf_path: &str, opf_xml: &str) -> Result<OpfInfo, CoreError> {
    let mut reader = Reader::from_str(opf_xml);
    reader.config_mut().trim_text(false);

    let mut title = String::new();
    let mut author = String::new();
    let mut manifest = HashMap::new();
    let mut spine_ids = Vec::new();
    let mut cover_id = None;
    let mut ncx_id = None;

    let mut active_tag: Option<&'static str> = None;
    let mut text_buf = String::new();

    loop {
        match reader.read_event() {
            Ok(Event::Start(ref e)) => {
                let name = String::from_utf8_lossy(e.local_name().as_ref()).to_ascii_lowercase();
                if name == "title" && title.is_empty() {
                    active_tag = Some("title");
                    text_buf.clear();
                } else if name == "creator" && author.is_empty() {
                    active_tag = Some("creator");
                    text_buf.clear();
                } else if name == "spine" {
                    if let Some(toc) = attr_value(e, b"toc") {
                        ncx_id = Some(toc);
                    }
                } else if name == "item" {
                    parse_manifest_item(e, &mut manifest);
                } else if name == "itemref" {
                    parse_itemref(e, &mut spine_ids);
                } else if name == "meta" {
                    parse_cover_meta(e, &mut cover_id);
                }
            }
            Ok(Event::Empty(ref e)) => {
                let name = String::from_utf8_lossy(e.local_name().as_ref()).to_ascii_lowercase();
                if name == "item" {
                    parse_manifest_item(e, &mut manifest);
                } else if name == "itemref" {
                    parse_itemref(e, &mut spine_ids);
                } else if name == "meta" {
                    parse_cover_meta(e, &mut cover_id);
                }
            }
            Ok(Event::Text(e)) if active_tag.is_some() => {
                let val = e
                    .unescape()
                    .map(|c| c.into_owned())
                    .unwrap_or_else(|_| String::from_utf8_lossy(e.as_ref()).into_owned());
                text_buf.push_str(&val);
            }
            Ok(Event::CData(e)) if active_tag.is_some() => {
                text_buf.push_str(&String::from_utf8_lossy(e.as_ref()));
            }
            Ok(Event::End(ref e)) => {
                let name = String::from_utf8_lossy(e.local_name().as_ref()).to_ascii_lowercase();
                if active_tag == Some("title") && name == "title" {
                    title = text_buf.trim().to_string();
                    active_tag = None;
                    text_buf.clear();
                } else if active_tag == Some("creator") && name == "creator" {
                    author = text_buf.trim().to_string();
                    active_tag = None;
                    text_buf.clear();
                }
            }
            Ok(Event::Eof) => break,
            Err(e) => {
                return Err(CoreError::Parse {
                    detail: format!("Failed to parse OPF: {e}"),
                });
            }
            _ => {}
        }
    }

    let normalized_opf = opf_path.replace('\\', "/");
    let opf_dir = match normalized_opf.rfind('/') {
        Some(pos) => normalized_opf[..pos].to_string(),
        None => String::new(),
    };

    Ok(OpfInfo {
        title,
        author,
        opf_dir,
        manifest,
        spine_ids,
        cover_id,
        ncx_id,
    })
}

fn parse_manifest_item(
    e: &quick_xml::events::BytesStart<'_>,
    manifest: &mut HashMap<String, OpfManifestItem>,
) {
    let mut id = String::new();
    let mut href = String::new();
    let mut media_type = String::new();
    let mut properties = String::new();

    for attr in e.attributes().flatten() {
        match attr.key.local_name().as_ref() {
            b"id" => id = String::from_utf8_lossy(&attr.value).into_owned(),
            b"href" => href = percent_decode(&String::from_utf8_lossy(&attr.value)),
            b"media-type" => media_type = String::from_utf8_lossy(&attr.value).into_owned(),
            b"properties" => properties = String::from_utf8_lossy(&attr.value).into_owned(),
            _ => {}
        }
    }
    if !id.is_empty() && !href.is_empty() {
        manifest.insert(
            id,
            OpfManifestItem {
                href,
                media_type,
                properties,
            },
        );
    }
}

fn parse_itemref(e: &quick_xml::events::BytesStart<'_>, spine_ids: &mut Vec<String>) {
    if let Some(linear) = attr_value(e, b"linear") {
        if linear.eq_ignore_ascii_case("no") {
            return;
        }
    }
    if let Some(idref) = attr_value(e, b"idref") {
        spine_ids.push(idref);
    }
}

fn parse_cover_meta(e: &quick_xml::events::BytesStart<'_>, cover_id: &mut Option<String>) {
    let mut name = String::new();
    let mut content = String::new();
    for attr in e.attributes().flatten() {
        match attr.key.local_name().as_ref() {
            b"name" => name = String::from_utf8_lossy(&attr.value).into_owned(),
            b"content" => content = String::from_utf8_lossy(&attr.value).into_owned(),
            _ => {}
        }
    }
    if name == "cover" && !content.is_empty() {
        *cover_id = Some(content);
    }
}

fn load_toc_titles(archive: &mut ZipArchive<File>, opf: &OpfInfo) -> HashMap<String, String> {
    let mut titles = HashMap::new();

    let ncx_href = opf
        .ncx_id
        .as_ref()
        .and_then(|id| opf.manifest.get(id))
        .map(|i| resolve_path(&opf.opf_dir, &i.href))
        .or_else(|| {
            opf.manifest
                .values()
                .find(|i| i.media_type == "application/x-dtbncx+xml")
                .map(|i| resolve_path(&opf.opf_dir, &i.href))
        });

    if let Some(ncx_path) = ncx_href {
        if let Ok(ncx_xml) = read_zip_string(archive, &ncx_path) {
            let ncx_dir = ncx_path
                .rfind('/')
                .map(|p| ncx_path[..p].to_string())
                .unwrap_or_default();
            parse_ncx_titles(&ncx_dir, &ncx_xml, &mut titles);
        }
    }

    if titles.is_empty() {
        if let Some(nav_item) = opf
            .manifest
            .values()
            .find(|i| i.properties.split_whitespace().any(|p| p == "nav"))
        {
            let nav_path = resolve_path(&opf.opf_dir, &nav_item.href);
            if let Ok(nav_xml) = read_zip_string(archive, &nav_path) {
                let nav_dir = nav_path
                    .rfind('/')
                    .map(|p| nav_path[..p].to_string())
                    .unwrap_or_default();
                parse_nav_titles(&nav_dir, &nav_xml, &mut titles);
            }
        }
    }

    titles
}

fn parse_ncx_titles(ncx_dir: &str, xml: &str, out: &mut HashMap<String, String>) {
    let mut reader = Reader::from_str(xml);
    reader.config_mut().trim_text(false);
    let mut in_text = false;
    let mut current_label = String::new();

    loop {
        match reader.read_event() {
            Ok(Event::Start(ref e)) => {
                let name = String::from_utf8_lossy(e.local_name().as_ref()).to_ascii_lowercase();
                if name == "text" {
                    in_text = true;
                    current_label.clear();
                } else if name == "content" {
                    commit_ncx_content(ncx_dir, e, &mut current_label, out);
                }
            }
            Ok(Event::Empty(ref e)) => {
                let name = String::from_utf8_lossy(e.local_name().as_ref()).to_ascii_lowercase();
                if name == "content" {
                    commit_ncx_content(ncx_dir, e, &mut current_label, out);
                }
            }
            Ok(Event::Text(e)) if in_text => {
                let t = e
                    .unescape()
                    .map(|c| c.into_owned())
                    .unwrap_or_else(|_| String::from_utf8_lossy(e.as_ref()).into_owned());
                current_label.push_str(&t);
            }
            Ok(Event::End(ref e)) => {
                if e.local_name().as_ref().eq_ignore_ascii_case(b"text") {
                    in_text = false;
                }
            }
            Ok(Event::Eof) | Err(_) => break,
            _ => {}
        }
    }
}

fn commit_ncx_content(
    ncx_dir: &str,
    e: &quick_xml::events::BytesStart<'_>,
    current_label: &mut String,
    out: &mut HashMap<String, String>,
) {
    if let Some(src) = attr_value(e, b"src") {
        let clean_src = src.split('#').next().unwrap_or(&src);
        let resolved = resolve_path(ncx_dir, &percent_decode(clean_src));
        let label = current_label.trim();
        if !label.is_empty() {
            out.entry(resolved).or_insert_with(|| label.to_string());
        }
        current_label.clear();
    }
}

fn parse_nav_titles(nav_dir: &str, xml: &str, out: &mut HashMap<String, String>) {
    let mut reader = Reader::from_str(xml);
    reader.config_mut().trim_text(false);
    let mut current_href: Option<String> = None;
    let mut label = String::new();

    loop {
        match reader.read_event() {
            Ok(Event::Start(ref e)) => {
                if e.local_name().as_ref().eq_ignore_ascii_case(b"a") {
                    current_href = attr_value(e, b"href").map(|h| {
                        let clean = h.split('#').next().unwrap_or(&h);
                        resolve_path(nav_dir, &percent_decode(clean))
                    });
                    label.clear();
                }
            }
            Ok(Event::Text(e)) if current_href.is_some() => {
                let t = e
                    .unescape()
                    .map(|c| c.into_owned())
                    .unwrap_or_else(|_| String::from_utf8_lossy(e.as_ref()).into_owned());
                label.push_str(&t);
            }
            Ok(Event::End(ref e)) => {
                if e.local_name().as_ref().eq_ignore_ascii_case(b"a") {
                    if let Some(href) = current_href.take() {
                        let trimmed = label.trim();
                        if !trimmed.is_empty() {
                            out.entry(href).or_insert_with(|| trimmed.to_string());
                        }
                    }
                    label.clear();
                }
            }
            Ok(Event::Eof) | Err(_) => break,
            _ => {}
        }
    }
}

fn attr_value(e: &quick_xml::events::BytesStart<'_>, key: &[u8]) -> Option<String> {
    for attr in e.attributes().flatten() {
        if attr.key.local_name().as_ref() == key {
            return Some(String::from_utf8_lossy(&attr.value).into_owned());
        }
    }
    None
}

fn read_zip_bytes(archive: &mut ZipArchive<File>, name: &str) -> Result<Vec<u8>, CoreError> {
    let normalized = name.replace('\\', "/");
    if let Ok(mut entry) = archive.by_name(&normalized) {
        let mut bytes = Vec::new();
        entry.read_to_end(&mut bytes)?;
        return Ok(bytes);
    }

    // Fallback: case-insensitive + backslash-normalized lookup for non-standard EPUB archives.
    let target_lower = normalized.trim_start_matches("./").to_ascii_lowercase();
    let mut matched_idx = None;
    for i in 0..archive.len() {
        if let Ok(entry) = archive.by_index(i) {
            let candidate = entry
                .name()
                .replace('\\', "/")
                .trim_start_matches("./")
                .to_ascii_lowercase();
            if candidate == target_lower {
                matched_idx = Some(i);
                break;
            }
        }
    }

    if let Some(idx) = matched_idx {
        let mut entry = archive.by_index(idx)?;
        let mut bytes = Vec::new();
        entry.read_to_end(&mut bytes)?;
        return Ok(bytes);
    }

    Err(CoreError::NotFound {
        detail: format!("ZIP entry not found: {name}"),
    })
}

fn read_zip_string(archive: &mut ZipArchive<File>, name: &str) -> Result<String, CoreError> {
    let bytes = read_zip_bytes(archive, name)?;
    Ok(crate::parser::txt::decode_text_bytes(&bytes))
}

fn resolve_path(base_dir: &str, rel: &str) -> String {
    let norm_base = base_dir.replace('\\', "/");
    let norm_rel = rel.replace('\\', "/");
    let combined = if norm_base.is_empty() || norm_rel.starts_with('/') {
        norm_rel.trim_start_matches('/').to_string()
    } else {
        format!("{norm_base}/{norm_rel}")
    };
    let mut parts: Vec<&str> = Vec::new();
    for seg in combined.split('/') {
        match seg {
            "" | "." => {}
            ".." => {
                parts.pop();
            }
            other => parts.push(other),
        }
    }
    parts.join("/")
}

fn percent_decode(input: &str) -> String {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(hex) = std::str::from_utf8(&bytes[i + 1..i + 3]) {
                if let Ok(val) = u8::from_str_radix(hex, 16) {
                    out.push(val);
                    i += 3;
                    continue;
                }
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}
