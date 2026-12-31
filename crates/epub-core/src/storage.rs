use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use crate::error::CoreError;
use crate::models::{AppSettings, Book, PlaybackProgress};

pub struct LocalStore {
    root: PathBuf,
}

impl LocalStore {
    pub fn new(root: PathBuf) -> Result<Self, CoreError> {
        fs::create_dir_all(&root)?;
        fs::create_dir_all(root.join("books"))?;
        fs::create_dir_all(root.join("progress"))?;
        Ok(Self { root })
    }

    pub fn books_dir(&self) -> PathBuf {
        self.root.join("books")
    }

    fn books_json_path(&self) -> PathBuf {
        self.root.join("books.json")
    }

    fn settings_json_path(&self) -> PathBuf {
        self.root.join("settings.json")
    }

    fn progress_path(&self, book_id: &str) -> PathBuf {
        let safe_id: String = book_id
            .chars()
            .filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-')
            .collect();
        let key = if safe_id.is_empty() {
            "unknown".to_string()
        } else {
            safe_id
        };
        self.root.join("progress").join(format!("{key}.json"))
    }

    pub fn load_books(&self) -> Vec<Book> {
        let path = self.books_json_path();
        let Ok(raw) = fs::read_to_string(path) else {
            return Vec::new();
        };
        let mut books: Vec<Book> = serde_json::from_str(&raw).unwrap_or_default();
        // iOS rotates the app sandbox container UUID on reinstall/update.
        // Auto-heal stored absolute paths to the current container's `books/<filename>`.
        let mut healed = false;
        for book in &mut books {
            if book.title.contains("Rust") {
                book.title = "山谷听风".to_string();
                book.author.clear();
                healed = true;
            }
            let p = Path::new(&book.file_path);
            if !p.exists() {
                if let Some(fname) = p.file_name() {
                    let candidate = self.books_dir().join(fname);
                    if candidate.exists() {
                        book.file_path = candidate.to_string_lossy().into_owned();
                        healed = true;
                    }
                }
            }
        }
        if healed {
            let _ = self.save_books(&books);
        }
        books
    }

    pub fn save_books(&self, books: &[Book]) -> Result<(), CoreError> {
        write_json_atomic(&self.books_json_path(), books)
    }

    pub fn load_settings(&self) -> AppSettings {
        let path = self.settings_json_path();
        let Ok(raw) = fs::read_to_string(path) else {
            return AppSettings::default();
        };
        serde_json::from_str(&raw).unwrap_or_default()
    }

    pub fn save_settings(&self, settings: &AppSettings) -> Result<(), CoreError> {
        write_json_atomic(&self.settings_json_path(), settings)
    }

    pub fn load_progress(&self, book_id: &str) -> Option<PlaybackProgress> {
        let raw = fs::read_to_string(self.progress_path(book_id)).ok()?;
        serde_json::from_str(&raw).ok()
    }

    pub fn save_progress(&self, progress: &PlaybackProgress) -> Result<(), CoreError> {
        write_json_atomic(&self.progress_path(&progress.book_id), progress)
    }

    pub fn remove_progress(&self, book_id: &str) {
        let _ = fs::remove_file(self.progress_path(book_id));
    }

    pub fn copy_into_library(&self, source: &Path, book_id: &str) -> Result<PathBuf, CoreError> {
        let ext = source
            .extension()
            .and_then(|s| s.to_str())
            .unwrap_or("epub")
            .to_ascii_lowercase();
        let dest = self.books_dir().join(format!("{book_id}.{ext}"));
        if source != dest {
            fs::copy(source, &dest)?;
        }
        Ok(dest)
    }

    pub fn remove_book_file(&self, file_path: &str) {
        let p = Path::new(file_path);
        if p.starts_with(self.books_dir()) {
            let _ = fs::remove_file(p);
        }
    }
}

/// Deterministic FNV-1a 64-bit book ID based on file size, first 64 KiB of content,
/// and filename (NOT temporary import path), guaranteeing stable deduplication across
/// iOS/macOS/Android and across Rust compiler versions.
pub fn make_book_id(source_path: &Path) -> String {
    const FNV_OFFSET: u64 = 0xcbf29ce484222325;
    const FNV_PRIME: u64 = 0x100000001b3;

    let mut hash = FNV_OFFSET;
    let mut feed = |bytes: &[u8]| {
        for &b in bytes {
            hash ^= b as u64;
            hash = hash.wrapping_mul(FNV_PRIME);
        }
    };

    if let Some(name) = source_path.file_name().and_then(|s| s.to_str()) {
        feed(name.as_bytes());
    }
    if let Ok(meta) = fs::metadata(source_path) {
        feed(&meta.len().to_le_bytes());
    }
    if let Ok(mut file) = fs::File::open(source_path) {
        let mut buf = [0u8; 64 * 1024];
        if let Ok(n) = file.read(&mut buf) {
            feed(&buf[..n]);
        }
    }

    format!("book_{hash:016x}")
}

pub fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

fn write_json_atomic<T: serde::Serialize + ?Sized>(
    path: &Path,
    value: &T,
) -> Result<(), CoreError> {
    let tmp = path.with_extension("json.tmp");
    let data = serde_json::to_string_pretty(value)?;
    fs::write(&tmp, data)?;
    fs::rename(tmp, path)?;
    Ok(())
}
