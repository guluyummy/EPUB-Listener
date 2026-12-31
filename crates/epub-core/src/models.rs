use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum BookFormat {
    Epub,
    Txt,
    Html,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct ChapterSummary {
    pub index: u32,
    pub title: String,
    pub href: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct Book {
    pub id: String,
    pub title: String,
    pub author: String,
    pub file_path: String,
    pub format: BookFormat,
    pub chapters: Vec<ChapterSummary>,
    pub imported_at_ms: i64,
    pub has_cover: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum BlockKind {
    Heading,
    Paragraph,
    Quote,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct ChapterBlock {
    pub kind: BlockKind,
    pub text: String,
    pub sentences: Vec<String>,
    pub start_sentence_index: u32,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct ChapterContent {
    pub chapter_index: u32,
    pub title: String,
    pub blocks: Vec<ChapterBlock>,
    pub sentences: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct PlaybackProgress {
    pub book_id: String,
    pub chapter_index: u32,
    pub sentence_index: u32,
    pub speed: f32,
    pub speaker_id: i32,
    pub updated_at_ms: i64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum TtsEngineMode {
    /// Built-in offline Kokoro-82M v1.1 (CoreML ANE on iOS/macOS, sherpa-onnx INT8 on Android Snapdragon)
    OfflineKokoro,
    /// Built-in offline Matcha-TTS zh-en (sherpa-onnx ONNX on both iOS and Android)
    OfflineMatcha,
    /// Native OS fallback speech (AVSpeechSynthesizer / Android TextToSpeech)
    System,
    /// OpenAI-compatible or Qwen DashScope HTTP TTS API (synthesized in Rust)
    OnlineApi,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum TtsApiProvider {
    OpenAi,
    Qwen,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Enum)]
pub enum AudioDenoiseLevel {
    Off,
    Light,
    Deep,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct TtsConfig {
    pub mode: TtsEngineMode,
    pub provider: TtsApiProvider,
    pub base_url: String,
    pub api_key: String,
    pub model: String,
    pub voice: String,
    pub kokoro_model_dir: String,
    pub kokoro_voice: String,
    #[serde(default)]
    pub matcha_model_dir: String,
    pub execution_provider: String,
    pub num_threads: u32,
    pub denoise_level: AudioDenoiseLevel,
}

impl Default for TtsConfig {
    fn default() -> Self {
        Self {
            mode: TtsEngineMode::OfflineKokoro,
            provider: TtsApiProvider::OpenAi,
            base_url: "https://api.openai.com/v1/audio/speech".to_string(),
            api_key: String::new(),
            model: "tts-1".to_string(),
            voice: "alloy".to_string(),
            kokoro_model_dir: String::new(),
            kokoro_voice: "zf_001".to_string(),
            matcha_model_dir: String::new(),
            execution_provider: "cpu".to_string(),
            num_threads: 4,
            denoise_level: AudioDenoiseLevel::Light,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize, uniffi::Enum)]
pub enum AppearanceMode {
    #[default]
    System,
    Light,
    Dark,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize, uniffi::Enum)]
pub enum AppLanguage {
    #[default]
    System,
    Zh,
    En,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct AppSettings {
    pub font_size: f32,
    pub reader_mode: bool,
    pub default_speed: f32,
    #[serde(default)]
    pub appearance: AppearanceMode,
    #[serde(default)]
    pub language: AppLanguage,
    pub tts: TtsConfig,
}

impl Default for AppSettings {
    fn default() -> Self {
        Self {
            font_size: 17.0,
            reader_mode: true,
            default_speed: 1.0,
            appearance: AppearanceMode::System,
            language: AppLanguage::System,
            tts: TtsConfig::default(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct SynthesizedAudio {
    pub audio_bytes: Vec<u8>,
    pub mime_type: String,
    pub sample_rate: u32,
    pub duration_ms: u32,
}
