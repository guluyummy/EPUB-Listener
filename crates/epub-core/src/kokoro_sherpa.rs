//! Exact C-ABI dynamic loader for `libsherpa-onnx-c-api` (v2.0.3+) supporting
//! Kokoro-82M multi-lang v1.1 INT8 on Android Snapdragon ARM64 (CPU / XNNPACK / NNAPI)
//! and desktop platforms without requiring link-time C++ toolchain dependencies.

use std::ffi::{c_char, c_float, c_int, c_void, CString};
use std::path::Path;
use std::sync::{Mutex, OnceLock};

use crate::audio_dsp::{decode_wav_pcm16_mono, encode_wav_pcm16, inspect_wav, process_pcm_f32};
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

pub const ZIPVOICE_CURATED_VOICES: &[&str] = &["news-female", "news-female-2", "leijun-1"];

pub const ZIPVOICE_REQUIRED_FILES: &[&str] = &[
    "encoder.int8.onnx",
    "decoder.int8.onnx",
    "vocos_24khz.onnx",
    "tokens.txt",
    "lexicon.txt",
];

pub fn missing_zipvoice_files(dir: &str) -> Vec<String> {
    let trimmed = dir.trim();
    if trimmed.is_empty() {
        return ZIPVOICE_REQUIRED_FILES
            .iter()
            .map(|s| (*s).to_string())
            .collect();
    }
    let root = Path::new(trimmed);
    ZIPVOICE_REQUIRED_FILES
        .iter()
        .filter(|name| !root.join(name).exists())
        .map(|s| (*s).to_string())
        .collect()
}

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
type OfflineTtsGenerateWithZipvoiceFn = unsafe extern "C" fn(
    *mut c_void,
    *const c_char,
    *const c_char,
    *const c_float,
    c_int,
    c_int,
    c_float,
    c_int,
) -> *const SherpaOnnxGeneratedAudio;
type DestroyAudioFn = unsafe extern "C" fn(*const SherpaOnnxGeneratedAudio);

struct SherpaApi {
    create: CreateOfflineTtsFn,
    destroy: DestroyOfflineTtsFn,
    generate: OfflineTtsGenerateFn,
    generate_zipvoice: Option<OfflineTtsGenerateWithZipvoiceFn>,
    destroy_audio: DestroyAudioFn,
}

unsafe impl Send for SherpaApi {}
unsafe impl Sync for SherpaApi {}

static SHERPA_API: OnceLock<Result<SherpaApi, String>> = OnceLock::new();

fn load_sherpa_api() -> Result<&'static SherpaApi, CoreError> {
    let res = SHERPA_API.get_or_init(|| unsafe {
        #[cfg(target_os = "ios")]
        let candidates = [
            "@rpath/SherpaOnnxC.framework/SherpaOnnxC",
            "SherpaOnnxC.framework/SherpaOnnxC",
            "libsherpa-onnx-c-api.dylib",
        ];
        #[cfg(target_os = "macos")]
        let candidates = ["libsherpa-onnx-c-api.dylib"];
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
                "未加载 libsherpa-onnx-c-api 动态库（Android 请确认 jniLibs/arm64-v8a 包含 libsherpa-onnx-c-api.so 与 libonnxruntime.so）"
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

        let zipvoice_sym = {
            let cname = CString::new("SherpaOnnxOfflineTtsGenerateWithZipvoice").unwrap();
            let ptr = libc::dlsym(handle, cname.as_ptr());
            if ptr.is_null() {
                None
            } else {
                Some(std::mem::transmute::<
                    *mut c_void,
                    OfflineTtsGenerateWithZipvoiceFn,
                >(ptr))
            }
        };

        Ok(SherpaApi {
            create: load_sym!("SherpaOnnxCreateOfflineTts", CreateOfflineTtsFn),
            destroy: load_sym!("SherpaOnnxDestroyOfflineTts", DestroyOfflineTtsFn),
            generate: load_sym!("SherpaOnnxOfflineTtsGenerate", OfflineTtsGenerateFn),
            generate_zipvoice: zipvoice_sym,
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
    let trimmed_provider = provider.trim();
    let normalized_provider = if trimmed_provider.is_empty() || trimmed_provider == "coreml-ane" {
        "cpu"
    } else {
        trimmed_provider
    };
    let cache_key = format!("{model_dir}|{threads}|{normalized_provider}");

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
        *guard = Some(CachedEngine {
            key: cache_key,
            ptr,
        });
    }

    let tts_ptr = guard.as_ref().unwrap().ptr;
    let c_text = CString::new(text).map_err(|_| CoreError::Tts {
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

fn default_zipvoice_prompt_text(voice: &str) -> &'static str {
    match voice.trim() {
        "news-female-2" => {
            "本台消息, 中共中央国务院, 近日印发关于构建数据基础制度, 更好发挥数据要素作用的意见."
        }
        "leijun-1" => "那还是36年前, 1987年. 我呢考上了武汉大学的计算机系.",
        _ => "各位村民, 大家新年好! 近期, 湖北省武汉市等多个地区",
    }
}

fn load_zipvoice_prompt(root: &Path, voice: &str) -> Result<(Vec<f32>, u32, String), CoreError> {
    let clean_voice = if voice.trim().is_empty() {
        "news-female"
    } else {
        voice.trim()
    };
    let wav_name = if clean_voice.ends_with(".wav") {
        clean_voice.to_string()
    } else {
        format!("{clean_voice}.wav")
    };

    let candidates = [
        root.join("test_wavs").join(&wav_name),
        root.join("prompts").join(&wav_name),
        root.join(&wav_name),
    ];
    let wav_path = candidates
        .iter()
        .find(|p| p.exists())
        .ok_or_else(|| CoreError::InvalidConfig {
            detail: format!("ZipVoice 缺少参考音色文件: {wav_name}"),
        })?;

    let wav_bytes = std::fs::read(wav_path)?;
    let (samples, sr) = decode_wav_pcm16_mono(&wav_bytes).map_err(|detail| CoreError::Tts {
        detail: format!("解析 ZipVoice 参考音频失败: {detail}"),
    })?;

    let mut prompt_text = default_zipvoice_prompt_text(clean_voice).to_string();
    for meta in [
        root.join("test_wavs/prompt.txt"),
        root.join("prompts/prompt.txt"),
    ] {
        if let Ok(content) = std::fs::read_to_string(&meta) {
            for line in content.lines() {
                if let Some((file_col, text_col)) = line.trim().split_once(' ') {
                    if file_col.trim() == wav_name {
                        let t = text_col.trim();
                        if !t.is_empty() {
                            prompt_text = t.to_string();
                        }
                        break;
                    }
                }
            }
        }
    }

    Ok((samples, sr, prompt_text))
}

pub fn synthesize_zipvoice_sherpa(
    model_dir: &str,
    text: &str,
    voice: &str,
    speed: f32,
    num_threads: u32,
    provider: &str,
    denoise: AudioDenoiseLevel,
) -> Result<SynthesizedAudio, CoreError> {
    let missing = missing_zipvoice_files(model_dir);
    if !missing.is_empty() {
        return Err(CoreError::InvalidConfig {
            detail: format!("ZipVoice 模型目录缺少文件: {}", missing.join(", ")),
        });
    }

    let api = load_sherpa_api()?;
    let generate_zv = api.generate_zipvoice.ok_or_else(|| CoreError::Tts {
        detail: "当前 sherpa-onnx 运行库不包含 ZipVoice 接口".to_string(),
    })?;

    let root = Path::new(model_dir);
    let (prompt_samples, prompt_sr, prompt_text) = load_zipvoice_prompt(root, voice)?;

    let threads = num_threads.clamp(1, 8) as c_int;
    let trimmed_provider = provider.trim();
    let normalized_provider = if trimmed_provider.is_empty() || trimmed_provider == "coreml-ane" {
        "cpu"
    } else {
        trimmed_provider
    };
    let cache_key = format!("zipvoice|{model_dir}|{threads}|{normalized_provider}");

    let mutex = CACHED_TTS.get_or_init(|| Mutex::new(None));
    let mut guard = mutex.lock().map_err(|_| CoreError::Tts {
        detail: "ZipVoice TTS engine lock poisoned".to_string(),
    })?;

    let needs_init = match guard.as_ref() {
        Some(cached) => cached.key != cache_key,
        None => true,
    };

    if needs_init {
        if let Some(old) = guard.take() {
            unsafe { (api.destroy)(old.ptr) };
        }
        // Try requested provider (e.g. "nnapi" or "cpu"); automatically fall back to "cpu"
        // if NNAPI rejects INT8 dynamic quantization ops on a given SoC.
        let ptr = match create_zipvoice_instance(api, root, threads, normalized_provider) {
            Ok(p) => p,
            Err(_) if normalized_provider != "cpu" => {
                create_zipvoice_instance(api, root, threads, "cpu")?
            }
            Err(e) => return Err(e),
        };
        *guard = Some(CachedEngine {
            key: cache_key,
            ptr,
        });
    }

    let tts_ptr = guard.as_ref().unwrap().ptr;
    let c_text = CString::new(text).map_err(|_| CoreError::Tts {
        detail: "朗读文本包含非法 NUL 字节".to_string(),
    })?;
    let c_prompt_text = CString::new(prompt_text).map_err(|_| CoreError::Tts {
        detail: "参考文本包含非法 NUL 字节".to_string(),
    })?;
    let clamped_speed = speed.clamp(0.5, 2.5);
    let num_steps: c_int = 4; // ZipVoice-Distill default: 4 flow-matching steps

    let audio_ptr = unsafe {
        generate_zv(
            tts_ptr,
            c_text.as_ptr(),
            c_prompt_text.as_ptr(),
            prompt_samples.as_ptr(),
            prompt_samples.len() as c_int,
            prompt_sr as c_int,
            clamped_speed,
            num_steps,
        )
    };
    if audio_ptr.is_null() {
        return Err(CoreError::Tts {
            detail: "ZipVoice 离线合成返回空音频".to_string(),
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
            detail: "ZipVoice 离线合成音频长度为 0".to_string(),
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

fn create_zipvoice_instance(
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

    let tokens = to_cstr(root.join("tokens.txt").to_string_lossy().into_owned())?;
    let encoder = to_cstr(root.join("encoder.int8.onnx").to_string_lossy().into_owned())?;
    let decoder = to_cstr(root.join("decoder.int8.onnx").to_string_lossy().into_owned())?;
    let vocoder = to_cstr(root.join("vocos_24khz.onnx").to_string_lossy().into_owned())?;
    let lexicon = to_cstr(root.join("lexicon.txt").to_string_lossy().into_owned())?;
    let data_dir = if root.join("espeak-ng-data").exists() {
        to_cstr(root.join("espeak-ng-data").to_string_lossy().into_owned())?
    } else {
        empty.clone()
    };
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
                tokens: tokens.as_ptr(),
                encoder: encoder.as_ptr(),
                decoder: decoder.as_ptr(),
                vocoder: vocoder.as_ptr(),
                data_dir: data_dir.as_ptr(),
                lexicon: lexicon.as_ptr(),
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
        rule_fsts: empty.as_ptr(),
        max_num_sentences: 1,
        rule_fars: empty.as_ptr(),
        silence_scale: 0.2,
    };

    let ptr = unsafe { (api.create)(&cfg) };
    if ptr.is_null() {
        return Err(CoreError::Tts {
            detail: format!("创建 sherpa-onnx ZipVoice 引擎失败（provider={provider}）"),
        });
    }
    Ok(ptr)
}
