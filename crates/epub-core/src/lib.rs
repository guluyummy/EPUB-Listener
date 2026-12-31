pub mod audio_dsp;
pub mod error;
pub mod kokoro_sherpa;
pub mod models;
pub mod parser;
pub mod storage;
pub mod text;
pub mod tts;

use std::path::{Path, PathBuf};
use std::sync::{Arc, RwLock};

use crate::error::CoreError;
use crate::models::{AppSettings, Book, ChapterContent, PlaybackProgress, SynthesizedAudio};
use crate::storage::{make_book_id, now_ms, LocalStore};
use crate::text::SentenceSplitter;

uniffi::setup_scaffolding!();

#[uniffi::export]
pub fn core_version() -> String {
    env!("CARGO_PKG_VERSION").to_string()
}

#[uniffi::export]
pub fn split_sentences_preview(text: String) -> Vec<String> {
    let cleaned = text::clean_text(&text);
    SentenceSplitter::default().split(&cleaned)
}

/// Shared Rust core engine exposed to Swift (iOS/macOS) and Kotlin (Android) via UniFFI.
#[derive(uniffi::Object)]
pub struct EpubCoreEngine {
    store: LocalStore,
    books: RwLock<Vec<Book>>,
    settings: RwLock<AppSettings>,
}

#[uniffi::export]
impl EpubCoreEngine {
    #[uniffi::constructor]
    pub fn new(data_dir: String) -> Result<Arc<Self>, CoreError> {
        let store = LocalStore::new(PathBuf::from(data_dir))?;
        let books = store.load_books();
        let settings = store.load_settings();
        Ok(Arc::new(Self {
            store,
            books: RwLock::new(books),
            settings: RwLock::new(settings),
        }))
    }

    pub fn list_books(&self) -> Vec<Book> {
        self.books.read().map(|b| b.clone()).unwrap_or_default()
    }

    pub fn import_book(&self, source_path: String) -> Result<Book, CoreError> {
        let src = Path::new(&source_path);
        if !src.exists() {
            return Err(CoreError::NotFound {
                detail: format!("文件不存在: {source_path}"),
            });
        }
        let format = parser::detect_format(src)?;
        let id = make_book_id(src);

        // Return existing book if already imported.
        if let Ok(existing) = self.books.read() {
            if let Some(found) = existing.iter().find(|b| b.id == id) {
                return Ok(found.clone());
            }
        }

        let stored_path = self.store.copy_into_library(src, &id)?;
        let book = parser::parse_book(id, &stored_path, format, now_ms())?;

        let mut guard = self.books.write().map_err(|_| CoreError::Io {
            detail: "Books lock poisoned".to_string(),
        })?;
        guard.insert(0, book.clone());
        self.store.save_books(&guard)?;
        Ok(book)
    }

    pub fn remove_book(&self, book_id: String) -> Result<(), CoreError> {
        let mut guard = self.books.write().map_err(|_| CoreError::Io {
            detail: "Books lock poisoned".to_string(),
        })?;
        if let Some(pos) = guard.iter().position(|b| b.id == book_id) {
            let removed = guard.remove(pos);
            self.store.remove_book_file(&removed.file_path);
            self.store.remove_progress(&book_id);
            self.store.save_books(&guard)?;
        }
        Ok(())
    }

    pub fn get_book_cover(&self, book_id: String) -> Result<Option<Vec<u8>>, CoreError> {
        let book = self.find_book(&book_id)?;
        parser::extract_cover(&book)
    }

    pub fn load_chapter(
        &self,
        book_id: String,
        chapter_index: u32,
    ) -> Result<ChapterContent, CoreError> {
        let book = self.find_book(&book_id)?;
        parser::load_chapter(&book, chapter_index)
    }

    pub fn get_progress(&self, book_id: String) -> Option<PlaybackProgress> {
        self.store.load_progress(&book_id)
    }

    pub fn save_progress(&self, mut progress: PlaybackProgress) -> Result<(), CoreError> {
        if progress.updated_at_ms == 0 {
            progress.updated_at_ms = now_ms();
        }
        self.store.save_progress(&progress)
    }

    pub fn get_settings(&self) -> AppSettings {
        self.settings.read().map(|s| s.clone()).unwrap_or_default()
    }

    pub fn save_settings(&self, settings: AppSettings) -> Result<(), CoreError> {
        let mut guard = self.settings.write().map_err(|_| CoreError::Io {
            detail: "Settings lock poisoned".to_string(),
        })?;
        *guard = settings.clone();
        self.store.save_settings(&settings)
    }

    pub fn check_kokoro_model_dir(&self, dir: String) -> Vec<String> {
        tts::check_kokoro_files(&dir)
    }

    pub fn curated_kokoro_voices(&self) -> Vec<String> {
        kokoro_sherpa::KOKORO_CURATED_VOICES
            .iter()
            .map(|s| (*s).to_string())
            .collect()
    }

    pub fn check_zipvoice_model_dir(&self, dir: String) -> Vec<String> {
        tts::check_zipvoice_files(&dir)
    }

    pub fn curated_zipvoice_voices(&self) -> Vec<String> {
        kokoro_sherpa::ZIPVOICE_CURATED_VOICES
            .iter()
            .map(|s| (*s).to_string())
            .collect()
    }

    pub fn synthesize_sentence(
        &self,
        text: String,
        speed: f32,
    ) -> Result<SynthesizedAudio, CoreError> {
        let settings = self.get_settings();
        tts::synthesize(&text, speed, &settings.tts)
    }

    /// Generate and import a built-in bilingual demo EPUB into the library so
    /// users on iOS Simulator or fresh installs can test reading & playback immediately.
    pub fn import_demo_book(&self) -> Result<Book, CoreError> {
        let demo_path = self.store.books_dir().join("demo_valley_wind.epub");
        if !demo_path.exists() {
            write_demo_epub(&demo_path)?;
        }
        self.import_book(demo_path.to_string_lossy().into_owned())
    }
}

fn write_demo_epub(path: &Path) -> Result<(), CoreError> {
    use std::io::Write;
    use zip::write::SimpleFileOptions;

    let file = std::fs::File::create(path)?;
    let mut zw = zip::ZipWriter::new(file);
    let opts = SimpleFileOptions::default();

    zw.start_file("META-INF/container.xml", opts)?;
    zw.write_all(
        r#"<?xml version="1.0"?>
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <rootfiles>
            <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
          </rootfiles>
        </container>"#
            .as_bytes(),
    )?;

    zw.start_file("OEBPS/content.opf", opts)?;
    zw.write_all(
        r#"<?xml version="1.0" encoding="utf-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:title>山谷听风</dc:title>
            <dc:creator></dc:creator>
          </metadata>
          <manifest>
            <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
            <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
            <item id="ch2" href="ch2.xhtml" media-type="application/xhtml+xml"/>
          </manifest>
          <spine toc="ncx">
            <itemref idref="ch1"/>
            <itemref idref="ch2"/>
          </spine>
        </package>"#
            .as_bytes(),
    )?;

    zw.start_file("OEBPS/toc.ncx", opts)?;
    zw.write_all(
        r#"<?xml version="1.0" encoding="utf-8"?>
        <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/">
          <navMap>
            <navPoint id="p1"><navLabel><text>第一章 清晨山谷</text></navLabel><content src="ch1.xhtml"/></navPoint>
            <navPoint id="p2"><navLabel><text>第二章 午后微风</text></navLabel><content src="ch2.xhtml"/></navPoint>
          </navMap>
        </ncx>"#
            .as_bytes(),
    )?;

    zw.start_file("OEBPS/ch1.xhtml", opts)?;
    zw.write_all(
        r#"<html xmlns="http://www.w3.org/1999/xhtml"><body>
        <h1>第一章 清晨山谷</h1>
        <p>清晨的薄雾笼罩着山谷，松林深处传来清脆的鸟鸣。旅人背起行囊，沿着青石小路缓缓向山顶走去。</p>
        <p>微风吹过耳畔，带来淡淡的松针清香。点击任意一句即可立刻跳转朗读，底部播放条支持倍速切换与锁屏控制。</p>
        <blockquote>静下来听一本书，时间会走得慢一些。</blockquote>
        </body></html>"#
            .as_bytes(),
    )?;

    zw.start_file("OEBPS/ch2.xhtml", opts)?;
    zw.write_all(
        r#"<html xmlns="http://www.w3.org/1999/xhtml"><body>
        <h1>第二章 午后微风</h1>
        <p>午后的阳光透过树梢洒在石阶上，远处的溪水声清晰可闻。翻开一页书，让声音陪着思绪慢慢远行。</p>
        <p>你可以在书架右上角导入自己的电子书，也可以在设置中自由切换本地语音、系统语音或在线语音。</p>
        </body></html>"#
            .as_bytes(),
    )?;

    zw.finish()?;
    Ok(())
}

impl EpubCoreEngine {
    fn find_book(&self, book_id: &str) -> Result<Book, CoreError> {
        let guard = self.books.read().map_err(|_| CoreError::Io {
            detail: "Books lock poisoned".to_string(),
        })?;
        guard
            .iter()
            .find(|b| b.id == book_id)
            .cloned()
            .ok_or_else(|| CoreError::NotFound {
                detail: format!("未找到书籍: {book_id}"),
            })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::audio_dsp::{encode_wav_pcm16, inspect_wav, process_pcm_f32};
    use crate::models::AudioDenoiseLevel;
    use std::io::Write;
    use zip::write::SimpleFileOptions;

    #[test]
    fn sentence_splitter_merges_short_and_splits_long() {
        let sample = "第一章开始了。风吹过山谷，带来松针的清香，远处的钟声缓缓回荡在夜色之中，旅人停下脚步凝望山顶的微光。";
        let sentences = split_sentences_preview(sample.to_string());
        assert!(!sentences.is_empty());
        assert!(sentences.iter().all(|s| s.chars().count() <= 60));
        let joined: String = sentences.concat();
        assert!(joined.contains("第一章开始了"));
        assert!(joined.contains("凝望山顶的微光"));
    }

    #[test]
    fn epub_import_parse_and_progress_roundtrip() {
        let tmp = tempfile::tempdir().unwrap();
        let epub_path = tmp.path().join("demo.epub");
        {
            let file = std::fs::File::create(&epub_path).unwrap();
            let mut zw = zip::ZipWriter::new(file);
            let opts = SimpleFileOptions::default();

            zw.start_file("META-INF/container.xml", opts).unwrap();
            zw.write_all(
                r#"<?xml version="1.0"?>
                <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
                  <rootfiles>
                    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
                  </rootfiles>
                </container>"#
                    .as_bytes(),
            )
            .unwrap();

            zw.start_file("OEBPS/content.opf", opts).unwrap();
            zw.write_all(
                r#"<?xml version="1.0" encoding="utf-8"?>
                <package xmlns="http://www.idpf.org/2007/opf" version="3.0">
                  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
                    <dc:title>山谷听风</dc:title>
                    <dc:creator>测试作者</dc:creator>
                  </metadata>
                  <manifest>
                    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
                    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
                  </manifest>
                  <spine toc="ncx">
                    <itemref idref="ch1"/>
                  </spine>
                </package>"#
                    .as_bytes(),
            )
            .unwrap();

            zw.start_file("OEBPS/toc.ncx", opts).unwrap();
            zw.write_all(
                r#"<?xml version="1.0" encoding="utf-8"?>
                <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/">
                  <navMap>
                    <navPoint id="p1"><navLabel><text>第一章 初入山谷</text></navLabel><content src="ch1.xhtml"/></navPoint>
                  </navMap>
                </ncx>"#
                    .as_bytes(),
            )
            .unwrap();

            zw.start_file("OEBPS/ch1.xhtml", opts).unwrap();
            zw.write_all(
                r#"<html xmlns="http://www.w3.org/1999/xhtml"><body>
                <h1>第一章 初入山谷</h1>
                <p>清晨的薄雾笼罩着山谷，松林深处传来清脆的鸟鸣。旅人背起行囊，沿着青石小路向山顶走去。</p>
                </body></html>"#
                    .as_bytes(),
            )
            .unwrap();
            zw.finish().unwrap();
        }

        let data_dir = tmp.path().join("app_data");
        let engine = EpubCoreEngine::new(data_dir.to_string_lossy().into_owned()).unwrap();
        let book = engine
            .import_book(epub_path.to_string_lossy().into_owned())
            .unwrap();

        assert_eq!(book.title, "山谷听风");
        assert_eq!(book.author, "测试作者");
        assert_eq!(book.chapters.len(), 1);
        assert_eq!(book.chapters[0].title, "第一章 初入山谷");

        let chapter = engine.load_chapter(book.id.clone(), 0).unwrap();
        assert_eq!(chapter.blocks.len(), 2);
        assert!(chapter.sentences.len() >= 2);

        engine
            .save_progress(PlaybackProgress {
                book_id: book.id.clone(),
                chapter_index: 0,
                sentence_index: 1,
                speed: 1.25,
                speaker_id: 0,
                updated_at_ms: 0,
            })
            .unwrap();
        let loaded = engine.get_progress(book.id.clone()).unwrap();
        assert_eq!(loaded.sentence_index, 1);
        assert!((loaded.speed - 1.25).abs() < 0.001);
    }

    #[test]
    fn txt_gbk_and_chapter_splitting_works() {
        let tmp = tempfile::tempdir().unwrap();
        let txt_path = tmp.path().join("novel.txt");
        let raw = "第一章 启程\n天色微明，远方山影渐清。\n第二章 渡河\n河水奔涌，木舟逆流而上。";
        let (encoded, _, _) = encoding_rs::GB18030.encode(raw);
        std::fs::write(&txt_path, &encoded).unwrap();

        let data_dir = tmp.path().join("data");
        let engine = EpubCoreEngine::new(data_dir.to_string_lossy().into_owned()).unwrap();
        let book = engine
            .import_book(txt_path.to_string_lossy().into_owned())
            .unwrap();
        assert_eq!(book.chapters.len(), 2);
        assert_eq!(book.chapters[0].title, "第一章 启程");
        assert_eq!(book.chapters[1].title, "第二章 渡河");

        let ch1 = engine.load_chapter(book.id, 1).unwrap();
        assert!(ch1.sentences[0].contains("河水奔涌"));
    }

    #[test]
    fn audio_dsp_produces_valid_wav() {
        let mut pcm: Vec<f32> = (0..1600).map(|i| (i as f32 * 0.05).sin() * 0.4).collect();
        process_pcm_f32(&mut pcm, 16_000, AudioDenoiseLevel::Light);
        let wav = encode_wav_pcm16(&pcm, 16_000);
        let (sr, ms) = inspect_wav(&wav);
        assert_eq!(sr, 16_000);
        assert_eq!(ms, 100);
    }

    #[test]
    fn demo_book_and_deduplication_across_paths() {
        let tmp = tempfile::tempdir().unwrap();
        let data_dir = tmp.path().join("data");
        let engine = EpubCoreEngine::new(data_dir.to_string_lossy().into_owned()).unwrap();

        let demo = engine.import_demo_book().unwrap();
        assert_eq!(demo.title, "山谷听风");
        assert!(demo.author.is_empty());
        assert_eq!(demo.chapters.len(), 2);

        // Copying the exact same file to a different temp directory should deduplicate to same book ID.
        let other_dir = tmp.path().join("ios_temp_pick_2");
        std::fs::create_dir_all(&other_dir).unwrap();
        let copied = other_dir.join("demo_valley_wind.epub");
        std::fs::copy(&demo.file_path, &copied).unwrap();

        let reimported = engine
            .import_book(copied.to_string_lossy().into_owned())
            .unwrap();
        assert_eq!(reimported.id, demo.id);
        assert_eq!(engine.list_books().len(), 1);
    }

    #[test]
    fn inspect_wav_handles_extra_metadata_chunks() {
        let mut wav = encode_wav_pcm16(&vec![0.1_f32; 1600], 16_000);
        // Inject a 12-byte JUNK chunk right after fmt chunk (offset 36) before `data`.
        let mut patched = Vec::new();
        patched.extend_from_slice(&wav[..36]);
        patched.extend_from_slice(b"JUNK");
        patched.extend_from_slice(&4u32.to_le_bytes());
        patched.extend_from_slice(&[0u8; 4]);
        patched.extend_from_slice(&wav[36..]);
        let riff_size = (patched.len() - 8) as u32;
        patched[4..8].copy_from_slice(&riff_size.to_le_bytes());
        wav = patched;

        let (sr, ms) = inspect_wav(&wav);
        assert_eq!(sr, 16_000);
        assert_eq!(ms, 100);
    }
}
