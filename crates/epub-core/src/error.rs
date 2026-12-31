use thiserror::Error;

#[derive(Debug, Error, uniffi::Error)]
pub enum CoreError {
    #[error("I/O error: {detail}")]
    Io { detail: String },

    #[error("Parse error: {detail}")]
    Parse { detail: String },

    #[error("Unsupported format: {detail}")]
    UnsupportedFormat { detail: String },

    #[error("Not found: {detail}")]
    NotFound { detail: String },

    #[error("TTS error: {detail}")]
    Tts { detail: String },

    #[error("Invalid configuration: {detail}")]
    InvalidConfig { detail: String },
}

impl From<std::io::Error> for CoreError {
    fn from(value: std::io::Error) -> Self {
        Self::Io {
            detail: value.to_string(),
        }
    }
}

impl From<serde_json::Error> for CoreError {
    fn from(value: serde_json::Error) -> Self {
        Self::Parse {
            detail: value.to_string(),
        }
    }
}

impl From<zip::result::ZipError> for CoreError {
    fn from(value: zip::result::ZipError) -> Self {
        Self::Parse {
            detail: format!("ZIP error: {value}"),
        }
    }
}
