//! Exact C-ABI dynamic loader for `libsherpa-onnx-c-api` (v2.0.3+) supporting
//! Kokoro-82M multi-lang v1.1 INT8 on Android Snapdragon ARM64 (CPU / XNNPACK / NNAPI)
//! and desktop platforms without requiring link-time C++ toolchain dependencies.

use std::collections::HashSet;
use std::ffi::{c_char, c_float, c_int, c_void, CString};
use std::path::Path;
use std::sync::{Mutex, OnceLock};

use crate::audio_dsp::{encode_wav_pcm16, inspect_wav, process_pcm_f32};
use crate::error::CoreError;
use crate::models::{AudioDenoiseLevel, SynthesizedAudio};

pub const KOKORO_CURATED_VOICES: &[&str] = &[
    "zf_001", "zf_002", "zf_003", "zf_004", "zf_005", "zm_009", "zm_010", "zm_011", "af_maple",
    "af_sol",
];

pub const KOKORO_REQUIRED_FILES: &[&str] = &[
    "model.int8.onnx",
    "voices.bin",
    "tokens.txt",
    "lexicon-zh.txt",
    "espeak-ng-data",
];

pub const MATCHA_REQUIRED_FILES: &[&str] = &[
    "model-steps-3.onnx",
    "vocos-16khz-univ.onnx",
    "lexicon.txt",
    "tokens.txt",
];

pub fn missing_kokoro_files(dir: &str) -> Vec<String> {
    let trimmed = dir.trim();
    if trimmed.is_empty() {
        return KOKORO_REQUIRED_FILES
            .iter()
            .map(|s| (*s).to_string())
            .collect();
    }
    let root = Path::new(trimmed);
    KOKORO_REQUIRED_FILES
        .iter()
        .filter(|name| !root.join(name).exists())
        .map(|s| (*s).to_string())
        .collect()
}

pub fn missing_matcha_files(dir: &str) -> Vec<String> {
    let trimmed = dir.trim();
    if trimmed.is_empty() {
        return MATCHA_REQUIRED_FILES
            .iter()
            .map(|s| (*s).to_string())
            .collect();
    }
    let root = Path::new(trimmed);
    MATCHA_REQUIRED_FILES
        .iter()
        .filter(|name| !root.join(name).exists())
        .map(|s| (*s).to_string())
        .collect()
}

pub fn voice_name_to_sid(voice: &str) -> i32 {
    KOKORO_CURATED_VOICES
        .iter()
        .position(|&v| v.eq_ignore_ascii_case(voice.trim()))
        .map(|i| i as i32)
        .unwrap_or(0)
}

// ============================================================================
// Exact C-ABI struct definitions matching sherpa-onnx v2.0.3 `c-api.h`
// ============================================================================

#[repr(C)]
struct SherpaOnnxOfflineTtsVitsModelConfig {
    model: *const c_char,
    lexicon: *const c_char,
    tokens: *const c_char,
    data_dir: *const c_char,
    noise_scale: c_float,
    noise_scale_w: c_float,
    length_scale: c_float,
    dict_dir: *const c_char,
}

#[repr(C)]
struct SherpaOnnxOfflineTtsMatchaModelConfig {
    acoustic_model: *const c_char,
    vocoder: *const c_char,
    lexicon: *const c_char,
    tokens: *const c_char,
    data_dir: *const c_char,
    noise_scale: c_float,
    length_scale: c_float,
    dict_dir: *const c_char,
}

#[repr(C)]
struct SherpaOnnxOfflineTtsKokoroModelConfig {
    model: *const c_char,
    voices: *const c_char,
    tokens: *const c_char,
    data_dir: *const c_char,
    length_scale: c_float,
    dict_dir: *const c_char,
    lexicon: *const c_char,
    lang: *const c_char,
}

#[repr(C)]
struct SherpaOnnxOfflineTtsKittenModelConfig {
    model: *const c_char,
    voices: *const c_char,
    tokens: *const c_char,
    data_dir: *const c_char,
    length_scale: c_float,
    lexicon: *const c_char,
}

#[repr(C)]
struct SherpaOnnxOfflineTtsZipVoiceModelConfig {
    tokens: *const c_char,
    encoder: *const c_char,
    decoder: *const c_char,
    vocoder: *const c_char,
    data_dir: *const c_char,
    lexicon: *const c_char,
    feat_scale: c_float,
    t_shift: c_float,
    target_rms: c_float,
    guidance_scale: c_float,
}

#[repr(C)]
struct SherpaOnnxOfflineTtsPocketModelConfig {
    lm_flow: *const c_char,
    lm_main: *const c_char,
    encoder: *const c_char,
    decoder: *const c_char,
    text_conditioner: *const c_char,
    vocab_json: *const c_char,
    token_scores_json: *const c_char,
    voice_embedding_cache_capacity: c_int,
}

#[repr(C)]
struct SherpaOnnxOfflineTtsSupertonicModelConfig {
    duration_predictor: *const c_char,
    text_encoder: *const c_char,
    vector_estimator: *const c_char,
    vocoder: *const c_char,
    tts_json: *const c_char,
    unicode_indexer: *const c_char,
    voice_style: *const c_char,
}

#[repr(C)]
struct SherpaOnnxOfflineTtsModelConfig {
    vits: SherpaOnnxOfflineTtsVitsModelConfig,
    num_threads: c_int,
    debug: c_int,
    provider: *const c_char,
    matcha: SherpaOnnxOfflineTtsMatchaModelConfig,
    kokoro: SherpaOnnxOfflineTtsKokoroModelConfig,
    kitten: SherpaOnnxOfflineTtsKittenModelConfig,
    zipvoice: SherpaOnnxOfflineTtsZipVoiceModelConfig,
    pocket: SherpaOnnxOfflineTtsPocketModelConfig,
    supertonic: SherpaOnnxOfflineTtsSupertonicModelConfig,
}

#[repr(C)]
struct SherpaOnnxOfflineTtsConfig {
    model: SherpaOnnxOfflineTtsModelConfig,
    rule_fsts: *const c_char,
    max_num_sentences: c_int,
    rule_fars: *const c_char,
    silence_scale: c_float,
}

#[repr(C)]
struct SherpaOnnxGeneratedAudio {
    samples: *const c_float,
    n: c_int,
    sample_rate: c_int,
}

type CreateOfflineTtsFn = unsafe extern "C" fn(*const SherpaOnnxOfflineTtsConfig) -> *mut c_void;
type DestroyOfflineTtsFn = unsafe extern "C" fn(*mut c_void);
type OfflineTtsGenerateFn = unsafe extern "C" fn(
    *mut c_void,
    *const c_char,
    c_int,
    c_float,
) -> *const SherpaOnnxGeneratedAudio;
type DestroyAudioFn = unsafe extern "C" fn(*const SherpaOnnxGeneratedAudio);

struct SherpaApi {
    create: CreateOfflineTtsFn,
    destroy: DestroyOfflineTtsFn,
    generate: OfflineTtsGenerateFn,
    destroy_audio: DestroyAudioFn,
}

unsafe impl Send for SherpaApi {}
unsafe impl Sync for SherpaApi {}

static SHERPA_API: OnceLock<Result<SherpaApi, String>> = OnceLock::new();

fn load_sherpa_api() -> Result<&'static SherpaApi, CoreError> {
    let res = SHERPA_API.get_or_init(|| unsafe {
        #[cfg(target_os = "ios")]
        let candidates = [
            "@executable_path/Frameworks/SherpaOnnxC.framework/SherpaOnnxC",
            "@rpath/SherpaOnnxC.framework/SherpaOnnxC",
            "SherpaOnnxC.framework/SherpaOnnxC",
        ];
        #[cfg(target_os = "macos")]
        let candidates = [
            "@executable_path/../Frameworks/SherpaOnnxC.framework/SherpaOnnxC",
            "@rpath/SherpaOnnxC.framework/SherpaOnnxC",
            "libsherpa-onnx-c-api.dylib",
        ];
        #[cfg(not(any(target_os = "ios", target_os = "macos")))]
        let candidates = ["libsherpa-onnx-c-api.so"];

        let mut handle: *mut c_void = std::ptr::null_mut();
        for lib in candidates {
            if let Ok(cname) = CString::new(lib) {
                handle = libc::dlopen(cname.as_ptr(), libc::RTLD_NOW | libc::RTLD_GLOBAL);
                if !handle.is_null() {
                    break;
                }
            }
        }
        if handle.is_null() {
            return Err(
                "未加载 sherpa-onnx 运行库（请确认安装包已内置 SherpaOnnxC.framework 或 libsherpa-onnx-c-api.so）"
                    .to_string(),
            );
        }

        macro_rules! load_sym {
            ($name:literal, $ty:ty) => {{
                let cname = CString::new($name).unwrap();
                let ptr = libc::dlsym(handle, cname.as_ptr());
                if ptr.is_null() {
                    return Err(format!("sherpa-onnx 缺少符号: {}", $name));
                }
                std::mem::transmute::<*mut c_void, $ty>(ptr)
            }};
        }

        Ok(SherpaApi {
            create: load_sym!("SherpaOnnxCreateOfflineTts", CreateOfflineTtsFn),
            destroy: load_sym!("SherpaOnnxDestroyOfflineTts", DestroyOfflineTtsFn),
            generate: load_sym!("SherpaOnnxOfflineTtsGenerate", OfflineTtsGenerateFn),
            destroy_audio: load_sym!("SherpaOnnxDestroyOfflineTtsGeneratedAudio", DestroyAudioFn),
        })
    });

    match res {
        Ok(api) => Ok(api),
        Err(msg) => Err(CoreError::Tts {
            detail: msg.clone(),
        }),
    }
}

struct CachedEngine {
    key: String,
    ptr: *mut c_void,
    en_lexicon: HashSet<String>,
}

unsafe impl Send for CachedEngine {}

static CACHED_TTS: OnceLock<Mutex<Option<CachedEngine>>> = OnceLock::new();

pub fn synthesize_kokoro_sherpa(
    model_dir: &str,
    text: &str,
    voice: &str,
    speed: f32,
    num_threads: u32,
    provider: &str,
    denoise: AudioDenoiseLevel,
) -> Result<SynthesizedAudio, CoreError> {
    let missing = missing_kokoro_files(model_dir);
    if !missing.is_empty() {
        return Err(CoreError::InvalidConfig {
            detail: format!("Kokoro 模型目录缺少文件: {}", missing.join(", ")),
        });
    }

    let api = load_sherpa_api()?;
    let threads = num_threads.clamp(1, 8) as c_int;
    let normalized_provider = if provider.trim().is_empty() {
        "cpu"
    } else {
        provider.trim()
    };
    let cache_key = format!("kokoro|{model_dir}|{threads}|{normalized_provider}");

    let mutex = CACHED_TTS.get_or_init(|| Mutex::new(None));
    let mut guard = mutex.lock().map_err(|_| CoreError::Tts {
        detail: "Kokoro TTS engine lock poisoned".to_string(),
    })?;

    let needs_init = match guard.as_ref() {
        Some(cached) => cached.key != cache_key,
        None => true,
    };

    if needs_init {
        if let Some(old) = guard.take() {
            unsafe { (api.destroy)(old.ptr) };
        }
        let ptr = create_kokoro_instance(api, Path::new(model_dir), threads, normalized_provider)?;
        let en_lexicon = load_ascii_lexicon(&Path::new(model_dir).join("lexicon-us-en.txt"));
        *guard = Some(CachedEngine {
            key: cache_key,
            ptr,
            en_lexicon,
        });
    }

    let cached = guard.as_ref().unwrap();
    let tts_ptr = cached.ptr;
    let en_fixed = preprocess_english_for_sherpa(text, &cached.en_lexicon);
    // Guard against kokoro-multi-lang-v1_1 occasionally reading Chinese period `。` as "dot".
    let cleaned_text = en_fixed
        .trim()
        .trim_end_matches('。')
        .replace('。', "，");
    let final_text = if cleaned_text.is_empty() {
        en_fixed.trim()
    } else {
        cleaned_text.as_str()
    };
    let c_text = CString::new(final_text).map_err(|_| CoreError::Tts {
        detail: "朗读文本包含非法 NUL 字节".to_string(),
    })?;
    let sid = voice_name_to_sid(voice);
    let clamped_speed = speed.clamp(0.5, 2.5);

    let audio_ptr = unsafe { (api.generate)(tts_ptr, c_text.as_ptr(), sid, clamped_speed) };
    if audio_ptr.is_null() {
        return Err(CoreError::Tts {
            detail: "Kokoro 离线合成返回空音频".to_string(),
        });
    }

    let (mut samples, sample_rate) = unsafe {
        let audio = &*audio_ptr;
        let len = audio.n.max(0) as usize;
        let sr = audio.sample_rate.max(16_000) as u32;
        let slice = if len > 0 && !audio.samples.is_null() {
            std::slice::from_raw_parts(audio.samples, len).to_vec()
        } else {
            Vec::new()
        };
        (api.destroy_audio)(audio_ptr);
        (slice, sr)
    };

    if samples.is_empty() {
        return Err(CoreError::Tts {
            detail: "Kokoro 离线合成音频长度为 0".to_string(),
        });
    }

    process_pcm_f32(&mut samples, sample_rate, denoise);
    let wav = encode_wav_pcm16(&samples, sample_rate);
    let (sr, duration_ms) = inspect_wav(&wav);

    Ok(SynthesizedAudio {
        audio_bytes: wav,
        mime_type: "audio/wav".to_string(),
        sample_rate: sr,
        duration_ms,
    })
}

fn create_kokoro_instance(
    api: &SherpaApi,
    root: &Path,
    num_threads: c_int,
    provider: &str,
) -> Result<*mut c_void, CoreError> {
    let empty = CString::new("").unwrap();
    let to_cstr = |p: String| -> Result<CString, CoreError> {
        CString::new(p).map_err(|_| CoreError::InvalidConfig {
            detail: "模型路径包含非法字符".to_string(),
        })
    };

    let model = to_cstr(root.join("model.int8.onnx").to_string_lossy().into_owned())?;
    let voices = to_cstr(root.join("voices.bin").to_string_lossy().into_owned())?;
    let tokens = to_cstr(root.join("tokens.txt").to_string_lossy().into_owned())?;
    let data_dir = to_cstr(root.join("espeak-ng-data").to_string_lossy().into_owned())?;
    let dict_dir = if root.join("dict").exists() {
        to_cstr(root.join("dict").to_string_lossy().into_owned())?
    } else {
        empty.clone()
    };

    let mut lexicons = Vec::new();
    for name in ["lexicon-us-en.txt", "lexicon-zh.txt"] {
        let p = root.join(name);
        if p.exists() {
            lexicons.push(p.to_string_lossy().into_owned());
        }
    }
    let lexicon = to_cstr(lexicons.join(","))?;

    let mut fsts = Vec::new();
    for name in ["phone-zh.fst", "date-zh.fst", "number-zh.fst"] {
        let p = root.join(name);
        if p.exists() {
            fsts.push(p.to_string_lossy().into_owned());
        }
    }
    let rule_fsts = to_cstr(fsts.join(","))?;
    let c_provider = to_cstr(provider.to_string())?;

    let cfg = SherpaOnnxOfflineTtsConfig {
        model: SherpaOnnxOfflineTtsModelConfig {
            vits: SherpaOnnxOfflineTtsVitsModelConfig {
                model: empty.as_ptr(),
                lexicon: empty.as_ptr(),
                tokens: empty.as_ptr(),
                data_dir: empty.as_ptr(),
                noise_scale: 0.667,
                noise_scale_w: 0.8,
                length_scale: 1.0,
                dict_dir: empty.as_ptr(),
            },
            num_threads,
            debug: 0,
            provider: c_provider.as_ptr(),
            matcha: SherpaOnnxOfflineTtsMatchaModelConfig {
                acoustic_model: empty.as_ptr(),
                vocoder: empty.as_ptr(),
                lexicon: empty.as_ptr(),
                tokens: empty.as_ptr(),
                data_dir: empty.as_ptr(),
                noise_scale: 0.667,
                length_scale: 1.0,
                dict_dir: empty.as_ptr(),
            },
            kokoro: SherpaOnnxOfflineTtsKokoroModelConfig {
                model: model.as_ptr(),
                voices: voices.as_ptr(),
                tokens: tokens.as_ptr(),
                data_dir: data_dir.as_ptr(),
                length_scale: 1.0,
                dict_dir: dict_dir.as_ptr(),
                lexicon: lexicon.as_ptr(),
                lang: empty.as_ptr(),
            },
            kitten: SherpaOnnxOfflineTtsKittenModelConfig {
                model: empty.as_ptr(),
                voices: empty.as_ptr(),
                tokens: empty.as_ptr(),
                data_dir: empty.as_ptr(),
                length_scale: 1.0,
                lexicon: empty.as_ptr(),
            },
            zipvoice: SherpaOnnxOfflineTtsZipVoiceModelConfig {
                tokens: empty.as_ptr(),
                encoder: empty.as_ptr(),
                decoder: empty.as_ptr(),
                vocoder: empty.as_ptr(),
                data_dir: empty.as_ptr(),
                lexicon: empty.as_ptr(),
                feat_scale: 0.1,
                t_shift: 0.5,
                target_rms: 0.1,
                guidance_scale: 1.0,
            },
            pocket: SherpaOnnxOfflineTtsPocketModelConfig {
                lm_flow: empty.as_ptr(),
                lm_main: empty.as_ptr(),
                encoder: empty.as_ptr(),
                decoder: empty.as_ptr(),
                text_conditioner: empty.as_ptr(),
                vocab_json: empty.as_ptr(),
                token_scores_json: empty.as_ptr(),
                voice_embedding_cache_capacity: 50,
            },
            supertonic: SherpaOnnxOfflineTtsSupertonicModelConfig {
                duration_predictor: empty.as_ptr(),
                text_encoder: empty.as_ptr(),
                vector_estimator: empty.as_ptr(),
                vocoder: empty.as_ptr(),
                tts_json: empty.as_ptr(),
                unicode_indexer: empty.as_ptr(),
                voice_style: empty.as_ptr(),
            },
        },
        rule_fsts: rule_fsts.as_ptr(),
        max_num_sentences: 1,
        rule_fars: empty.as_ptr(),
        silence_scale: 0.2,
    };

    let ptr = unsafe { (api.create)(&cfg) };
    if ptr.is_null() {
        return Err(CoreError::Tts {
            detail: format!("创建 sherpa-onnx Kokoro 引擎失败（provider={provider}）"),
        });
    }
    Ok(ptr)
}

pub fn synthesize_matcha_sherpa(
    model_dir: &str,
    text: &str,
    speed: f32,
    num_threads: u32,
    provider: &str,
    denoise: AudioDenoiseLevel,
) -> Result<SynthesizedAudio, CoreError> {
    let missing = missing_matcha_files(model_dir);
    if !missing.is_empty() {
        return Err(CoreError::InvalidConfig {
            detail: format!("Matcha 模型目录缺少文件: {}", missing.join(", ")),
        });
    }

    let api = load_sherpa_api()?;
    let threads = num_threads.clamp(1, 8) as c_int;
    let normalized_provider = match provider.trim() {
        "cpu" | "coreml" | "nnapi" | "xnnpack" => provider.trim(),
        _ => "cpu",
    };
    let cache_key = format!("matcha|{model_dir}|{threads}|{normalized_provider}");

    let mutex = CACHED_TTS.get_or_init(|| Mutex::new(None));
    let mut guard = mutex.lock().map_err(|_| CoreError::Tts {
        detail: "Matcha TTS engine lock poisoned".to_string(),
    })?;

    let needs_init = match guard.as_ref() {
        Some(cached) => cached.key != cache_key,
        None => true,
    };

    if needs_init {
        if let Some(old) = guard.take() {
            unsafe { (api.destroy)(old.ptr) };
        }
        let ptr = create_matcha_instance(api, Path::new(model_dir), threads, normalized_provider)?;
        let en_lexicon = load_ascii_lexicon(&Path::new(model_dir).join("lexicon.txt"));
        *guard = Some(CachedEngine {
            key: cache_key,
            ptr,
            en_lexicon,
        });
    }

    let cached = guard.as_ref().unwrap();
    let tts_ptr = cached.ptr;
    let en_fixed = preprocess_english_for_sherpa(text, &cached.en_lexicon);
    let c_text = CString::new(en_fixed.trim()).map_err(|_| CoreError::Tts {
        detail: "朗读文本包含非法 NUL 字节".to_string(),
    })?;
    let clamped_speed = speed.clamp(0.5, 2.5);

    let audio_ptr = unsafe { (api.generate)(tts_ptr, c_text.as_ptr(), 0, clamped_speed) };
    if audio_ptr.is_null() {
        return Err(CoreError::Tts {
            detail: "Matcha 离线合成返回空音频".to_string(),
        });
    }

    let (mut samples, sample_rate) = unsafe {
        let audio = &*audio_ptr;
        let len = audio.n.max(0) as usize;
        let sr = audio.sample_rate.max(16_000) as u32;
        let slice = if len > 0 && !audio.samples.is_null() {
            std::slice::from_raw_parts(audio.samples, len).to_vec()
        } else {
            Vec::new()
        };
        (api.destroy_audio)(audio_ptr);
        (slice, sr)
    };

    if samples.is_empty() {
        return Err(CoreError::Tts {
            detail: "Matcha 离线合成音频长度为 0".to_string(),
        });
    }

    process_pcm_f32(&mut samples, sample_rate, denoise);
    let wav = encode_wav_pcm16(&samples, sample_rate);
    let (sr, duration_ms) = inspect_wav(&wav);

    Ok(SynthesizedAudio {
        audio_bytes: wav,
        mime_type: "audio/wav".to_string(),
        sample_rate: sr,
        duration_ms,
    })
}

fn create_matcha_instance(
    api: &SherpaApi,
    root: &Path,
    num_threads: c_int,
    provider: &str,
) -> Result<*mut c_void, CoreError> {
    let empty = CString::new("").unwrap();
    let to_cstr = |p: String| -> Result<CString, CoreError> {
        CString::new(p).map_err(|_| CoreError::InvalidConfig {
            detail: "模型路径包含非法字符".to_string(),
        })
    };

    let acoustic = to_cstr(root.join("model-steps-3.onnx").to_string_lossy().into_owned())?;
    let vocoder = to_cstr(root.join("vocos-16khz-univ.onnx").to_string_lossy().into_owned())?;
    let lexicon = to_cstr(root.join("lexicon.txt").to_string_lossy().into_owned())?;
    let tokens = to_cstr(root.join("tokens.txt").to_string_lossy().into_owned())?;
    let data_dir = if root.join("espeak-ng-data").exists() {
        to_cstr(root.join("espeak-ng-data").to_string_lossy().into_owned())?
    } else {
        empty.clone()
    };

    let mut fsts = Vec::new();
    for name in ["phone-zh.fst", "date-zh.fst", "number-zh.fst"] {
        let p = root.join(name);
        if p.exists() {
            fsts.push(p.to_string_lossy().into_owned());
        }
    }
    let rule_fsts = to_cstr(fsts.join(","))?;
    let c_provider = to_cstr(provider.to_string())?;

    let cfg = SherpaOnnxOfflineTtsConfig {
        model: SherpaOnnxOfflineTtsModelConfig {
            vits: SherpaOnnxOfflineTtsVitsModelConfig {
                model: empty.as_ptr(),
                lexicon: empty.as_ptr(),
                tokens: empty.as_ptr(),
                data_dir: empty.as_ptr(),
                noise_scale: 0.667,
                noise_scale_w: 0.8,
                length_scale: 1.0,
                dict_dir: empty.as_ptr(),
            },
            num_threads,
            debug: 0,
            provider: c_provider.as_ptr(),
            matcha: SherpaOnnxOfflineTtsMatchaModelConfig {
                acoustic_model: acoustic.as_ptr(),
                vocoder: vocoder.as_ptr(),
                lexicon: lexicon.as_ptr(),
                tokens: tokens.as_ptr(),
                data_dir: data_dir.as_ptr(),
                noise_scale: 0.667,
                length_scale: 1.0,
                dict_dir: empty.as_ptr(),
            },
            kokoro: SherpaOnnxOfflineTtsKokoroModelConfig {
                model: empty.as_ptr(),
                voices: empty.as_ptr(),
                tokens: empty.as_ptr(),
                data_dir: empty.as_ptr(),
                length_scale: 1.0,
                dict_dir: empty.as_ptr(),
                lexicon: empty.as_ptr(),
                lang: empty.as_ptr(),
            },
            kitten: SherpaOnnxOfflineTtsKittenModelConfig {
                model: empty.as_ptr(),
                voices: empty.as_ptr(),
                tokens: empty.as_ptr(),
                data_dir: empty.as_ptr(),
                length_scale: 1.0,
                lexicon: empty.as_ptr(),
            },
            zipvoice: SherpaOnnxOfflineTtsZipVoiceModelConfig {
                tokens: empty.as_ptr(),
                encoder: empty.as_ptr(),
                decoder: empty.as_ptr(),
                vocoder: empty.as_ptr(),
                data_dir: empty.as_ptr(),
                lexicon: empty.as_ptr(),
                feat_scale: 0.1,
                t_shift: 0.5,
                target_rms: 0.1,
                guidance_scale: 1.0,
            },
            pocket: SherpaOnnxOfflineTtsPocketModelConfig {
                lm_flow: empty.as_ptr(),
                lm_main: empty.as_ptr(),
                encoder: empty.as_ptr(),
                decoder: empty.as_ptr(),
                text_conditioner: empty.as_ptr(),
                vocab_json: empty.as_ptr(),
                token_scores_json: empty.as_ptr(),
                voice_embedding_cache_capacity: 50,
            },
            supertonic: SherpaOnnxOfflineTtsSupertonicModelConfig {
                duration_predictor: empty.as_ptr(),
                text_encoder: empty.as_ptr(),
                vector_estimator: empty.as_ptr(),
                vocoder: empty.as_ptr(),
                tts_json: empty.as_ptr(),
                unicode_indexer: empty.as_ptr(),
                voice_style: empty.as_ptr(),
            },
        },
        rule_fsts: rule_fsts.as_ptr(),
        max_num_sentences: 1,
        rule_fars: empty.as_ptr(),
        silence_scale: 0.2,
    };

    let ptr = unsafe { (api.create)(&cfg) };
    if ptr.is_null() {
        return Err(CoreError::Tts {
            detail: format!("创建 sherpa-onnx Matcha 引擎失败（provider={provider}）"),
        });
    }
    Ok(ptr)
}

// ============================================================================
// English OOV preprocessor for sherpa-onnx v2.0+ (Matcha & Kokoro)
// Since sherpa-onnx v2.0 removed espeak-ng, any English word missing from
// lexicon.txt / lexicon-us-en.txt (e.g. EBITDA, DCF, ChatGPT, iPhone, Buffett,
// Microsoft, fullwidth ＡＩ) would otherwise be silently dropped.
// ============================================================================

const FORCE_SPELL_ACRONYMS: &[&str] = &[
    "ai", "it", "us", "uk", "eu", "pe", "pb", "ps", "ev", "roe", "roa", "roic",
    "wacc", "dcf", "ipo", "etf", "gdp", "cpi", "ppi", "ceo", "cfo", "cto", "coo",
    "api", "sdk", "cpu", "gpu", "npu", "llm", "gpt", "pdf", "epub", "url", "http",
    "sql", "app", "mba", "cfa", "esg", "gaap", "ebitda", "ebit", "irr", "npv",
    "vc", "lp", "gp", "ma", "rd", "pr", "hr", "qa", "ui", "ux", "os", "ios",
];

fn load_ascii_lexicon(path: &Path) -> HashSet<String> {
    let mut set = HashSet::with_capacity(180_000);
    if let Ok(content) = std::fs::read_to_string(path) {
        for line in content.lines() {
            if let Some((word, _)) = line.split_once(' ') {
                if !word.is_empty() && word.is_ascii() {
                    set.insert(word.to_ascii_lowercase());
                }
            }
        }
    }
    set
}

fn spell_letters(lower: &str) -> String {
    lower
        .chars()
        .filter(|c| c.is_ascii_alphabetic())
        .map(|c| c.to_string())
        .collect::<Vec<_>>()
        .join(" ")
}

fn split_camel_case(word: &str) -> Vec<String> {
    let chars: Vec<char> = word.chars().collect();
    if chars.len() < 2 {
        return vec![word.to_string()];
    }
    let mut parts = Vec::new();
    let mut cur = String::new();
    cur.push(chars[0]);
    for i in 1..chars.len() {
        let prev = chars[i - 1];
        let ch = chars[i];
        let next_is_lower = i + 1 < chars.len() && chars[i + 1].is_ascii_lowercase();
        let split_here = (prev.is_ascii_lowercase() && ch.is_ascii_uppercase())
            || (prev.is_ascii_uppercase() && ch.is_ascii_uppercase() && next_is_lower);
        if split_here {
            parts.push(cur);
            cur = ch.to_string();
        } else {
            cur.push(ch);
        }
    }
    if !cur.is_empty() {
        parts.push(cur);
    }
    parts
}

fn resolve_single_en(word: &str, lexicon: &HashSet<String>) -> String {
    let lower = word.to_ascii_lowercase();
    let is_all_caps =
        word.len() >= 2 && word.len() <= 8 && word.chars().all(|c| c.is_ascii_uppercase());

    if is_all_caps && FORCE_SPELL_ACRONYMS.contains(&lower.as_str()) {
        return spell_letters(&lower);
    }
    if lexicon.contains(&lower) {
        return lower;
    }
    if is_all_caps {
        return spell_letters(&lower);
    }
    if lower.len() == 1 {
        return lower;
    }

    // Try stripping possessive / common inflections
    if let Some(stem) = lower.strip_suffix("'s") {
        if lexicon.contains(stem) {
            return format!("{stem} s");
        }
    }
    for suffix in ["ies", "es", "s", "ed", "ing", "ly"] {
        if lower.len() > suffix.len() + 2 {
            if let Some(stem) = lower.strip_suffix(suffix) {
                if lexicon.contains(stem) {
                    return stem.to_string();
                }
                let with_e = format!("{stem}e");
                if lexicon.contains(&with_e) {
                    return with_e;
                }
            }
        }
    }

    // Try splitting compound words into two known lexicon words (e.g. microsoft -> micro soft, openai -> open a i)
    if lower.len() >= 5 && lower.chars().all(|c| c.is_ascii_alphabetic()) {
        for cut in (3..=(lower.len() - 2)).rev() {
            let left = &lower[..cut];
            let right = &lower[cut..];
            if lexicon.contains(left) {
                if lexicon.contains(right) {
                    return format!("{left} {right}");
                }
                if right.len() <= 3 {
                    return format!("{left} {}", spell_letters(right));
                }
            }
        }
        // Doubled trailing letter (e.g. buffett -> buffet)
        let bytes = lower.as_bytes();
        if bytes.len() >= 5 && bytes[bytes.len() - 1] == bytes[bytes.len() - 2] {
            let trimmed = &lower[..lower.len() - 1];
            if lexicon.contains(trimmed) {
                return trimmed.to_string();
            }
        }
    }

    // Guaranteed non-skipping fallback: spell letters so every English token is spoken.
    spell_letters(&lower)
}

fn resolve_en_token(word: &str, lexicon: &HashSet<String>) -> String {
    let lower = word.to_ascii_lowercase();
    let is_all_caps =
        word.len() >= 2 && word.len() <= 8 && word.chars().all(|c| c.is_ascii_uppercase());
    if is_all_caps && FORCE_SPELL_ACRONYMS.contains(&lower.as_str()) {
        return spell_letters(&lower);
    }
    if lexicon.contains(&lower) {
        return lower;
    }
    if is_all_caps {
        return spell_letters(&lower);
    }
    let parts = split_camel_case(word);
    if parts.len() > 1 {
        return parts
            .iter()
            .map(|p| resolve_single_en(p, lexicon))
            .collect::<Vec<_>>()
            .join(" ");
    }
    resolve_single_en(word, lexicon)
}

pub fn preprocess_english_for_sherpa(raw: &str, lexicon: &HashSet<String>) -> String {
    if lexicon.is_empty() {
        return raw.to_string();
    }
    // 1. Normalize fullwidth Latin and curly apostrophes.
    let mut norm = String::with_capacity(raw.len());
    for ch in raw.chars() {
        let v = ch as u32;
        if (0xFF21..=0xFF3A).contains(&v) || (0xFF41..=0xFF5A).contains(&v) {
            if let Some(ascii) = char::from_u32(v - 0xFEE0) {
                norm.push(ascii);
                continue;
            }
        }
        if ch == '\u{2019}' || ch == '\u{2018}' || ch == '\u{FF07}' {
            norm.push('\'');
            continue;
        }
        norm.push(ch);
    }

    if !norm.chars().any(|c| c.is_ascii_alphabetic()) {
        return raw.to_string();
    }

    let chars: Vec<char> = norm.chars().collect();
    let mut out = String::with_capacity(norm.len() + 32);
    let mut i = 0;
    while i < chars.len() {
        if chars[i].is_ascii_alphabetic() {
            let start = i;
            i += 1;
            while i < chars.len()
                && (chars[i].is_ascii_alphabetic()
                    || (chars[i] == '\''
                        && i + 1 < chars.len()
                        && chars[i + 1].is_ascii_alphabetic()))
            {
                i += 1;
            }
            let word: String = chars[start..i].iter().collect();
            let resolved = resolve_en_token(&word, lexicon);
            if let Some(prev) = out.chars().last() {
                if !prev.is_whitespace() && !prev.is_ascii_punctuation() {
                    out.push(' ');
                }
            }
            out.push_str(&resolved);
            if i < chars.len() && !chars[i].is_whitespace() && !chars[i].is_ascii_punctuation() {
                out.push(' ');
            }
        } else if (chars[i] == '/' || chars[i] == '-')
            && i > 0
            && i + 1 < chars.len()
            && chars[i - 1].is_ascii_alphabetic()
            && chars[i + 1].is_ascii_alphabetic()
        {
            out.push(' ');
            i += 1;
        } else if chars[i] == '&'
            && i > 0
            && i + 1 < chars.len()
            && chars[i - 1].is_ascii_alphabetic()
            && chars[i + 1].is_ascii_alphabetic()
        {
            out.push_str(" and ");
            i += 1;
        } else {
            out.push(chars[i]);
            i += 1;
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn english_sherpa_preprocessor_handles_acronyms_fullwidth_and_compounds() {
        let mut lex = HashSet::new();
        for w in [
            "a", "b", "c", "d", "e", "f", "g", "i", "p", "r", "s", "t", "chat", "phone",
            "micro", "soft", "open", "buffet", "market", "don't", "and",
        ] {
            lex.insert(w.to_string());
        }
        let s = "我们看ＡＩ、EBITDA、P/E、S&P、ChatGPT、Microsoft、Buffett 和 don’t。";
        let out = preprocess_english_for_sherpa(s, &lex);
        assert!(out.contains("a i"), "out={out}");
        assert!(out.contains("e b i t d a"), "out={out}");
        assert!(out.contains("p e"), "out={out}");
        assert!(out.contains("s and p"), "out={out}");
        assert!(out.contains("chat g p t"), "out={out}");
        assert!(out.contains("micro soft"), "out={out}");
        assert!(out.contains("buffet"), "out={out}");
        assert!(out.contains("don't"), "out={out}");
    }
}
