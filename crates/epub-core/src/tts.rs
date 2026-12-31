use std::io::Read;
use std::sync::OnceLock;
use std::time::Duration;

use crate::audio_dsp::inspect_wav;
use crate::error::CoreError;
use crate::kokoro_sherpa::{
    missing_kokoro_files, missing_zipvoice_files, synthesize_kokoro_sherpa,
    synthesize_zipvoice_sherpa,
};
use crate::models::{SynthesizedAudio, TtsApiProvider, TtsConfig, TtsEngineMode};

static HTTP_AGENT: OnceLock<ureq::Agent> = OnceLock::new();

fn http_agent() -> &'static ureq::Agent {
    HTTP_AGENT.get_or_init(|| {
        ureq::AgentBuilder::new()
            .timeout_connect(Duration::from_secs(15))
            .timeout_read(Duration::from_secs(30))
            .timeout_write(Duration::from_secs(15))
            .build()
    })
}

pub fn check_kokoro_files(dir: &str) -> Vec<String> {
    missing_kokoro_files(dir)
}

pub fn check_zipvoice_files(dir: &str) -> Vec<String> {
    missing_zipvoice_files(dir)
}

pub fn synthesize(
    text: &str,
    speed: f32,
    config: &TtsConfig,
) -> Result<SynthesizedAudio, CoreError> {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return Err(CoreError::InvalidConfig {
            detail: "朗读文本为空".to_string(),
        });
    }

    match config.mode {
        TtsEngineMode::System => Err(CoreError::InvalidConfig {
            detail: "当前处于系统语音模式，请由原生层 AVSpeechSynthesizer / Android TTS 直接朗读"
                .to_string(),
        }),
        TtsEngineMode::OnlineApi => synthesize_online(trimmed, speed, config),
        TtsEngineMode::OfflineKokoro => synthesize_kokoro_sherpa(
            &config.kokoro_model_dir,
            trimmed,
            &config.kokoro_voice,
            speed,
            config.num_threads,
            &config.execution_provider,
            config.denoise_level,
        ),
        TtsEngineMode::OfflineZipVoice => synthesize_zipvoice_sherpa(
            &config.zipvoice_model_dir,
            trimmed,
            &config.zipvoice_voice,
            speed,
            config.num_threads,
            &config.execution_provider,
            config.denoise_level,
        ),
    }
}

fn synthesize_online(
    text: &str,
    speed: f32,
    config: &TtsConfig,
) -> Result<SynthesizedAudio, CoreError> {
    if config.base_url.trim().is_empty() || config.api_key.trim().is_empty() {
        return Err(CoreError::InvalidConfig {
            detail: "请先在设置中填写在线 TTS API URL 和 API Key".to_string(),
        });
    }

    match config.provider {
        TtsApiProvider::OpenAi => {
            let payload = serde_json::json!({
                "model": config.model,
                "input": text,
                "voice": config.voice,
                "response_format": "wav",
                "speed": speed.clamp(0.5, 2.5),
            });
            let resp = http_agent()
                .post(config.base_url.trim())
                .set(
                    "Authorization",
                    &format!("Bearer {}", config.api_key.trim()),
                )
                .set("Content-Type", "application/json")
                .send_json(payload)
                .map_err(|e| CoreError::Tts {
                    detail: format!("OpenAI TTS 请求失败: {e}"),
                })?;

            let mime = resp.content_type().to_string();
            let mut bytes = Vec::new();
            resp.into_reader()
                .take(32 * 1024 * 1024)
                .read_to_end(&mut bytes)?;
            let (sample_rate, duration_ms) = inspect_wav(&bytes);

            Ok(SynthesizedAudio {
                audio_bytes: bytes,
                mime_type: mime,
                sample_rate,
                duration_ms,
            })
        }
        TtsApiProvider::Qwen => {
            let payload = serde_json::json!({
                "model": config.model,
                "input": {
                    "text": text,
                    "voice": config.voice,
                }
            });
            let resp = http_agent()
                .post(config.base_url.trim())
                .set(
                    "Authorization",
                    &format!("Bearer {}", config.api_key.trim()),
                )
                .set("Content-Type", "application/json")
                .send_json(payload)
                .map_err(|e| CoreError::Tts {
                    detail: format!("Qwen TTS 请求失败: {e}"),
                })?;

            let json: serde_json::Value = resp.into_json().map_err(|e| CoreError::Tts {
                detail: format!("Qwen TTS 响应解析失败: {e}"),
            })?;

            let audio_url =
                json["output"]["audio"]["url"]
                    .as_str()
                    .ok_or_else(|| CoreError::Tts {
                        detail: format!("Qwen 响应缺少音频地址: {json}"),
                    })?;

            let audio_resp = http_agent()
                .get(audio_url)
                .call()
                .map_err(|e| CoreError::Tts {
                    detail: format!("下载 Qwen 音频失败: {e}"),
                })?;
            let mime = audio_resp.content_type().to_string();
            let mut bytes = Vec::new();
            audio_resp
                .into_reader()
                .take(32 * 1024 * 1024)
                .read_to_end(&mut bytes)?;
            let (sample_rate, duration_ms) = inspect_wav(&bytes);

            Ok(SynthesizedAudio {
                audio_bytes: bytes,
                mime_type: mime,
                sample_rate,
                duration_ms,
            })
        }
    }
}
