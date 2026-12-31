use crate::models::AudioDenoiseLevel;

/// Apply lightweight noise gate, peak normalization (-1 dBFS), and click-free fade-in/out.
pub fn process_pcm_f32(samples: &mut [f32], sample_rate: u32, denoise: AudioDenoiseLevel) {
    if samples.is_empty() {
        return;
    }

    let gate = match denoise {
        AudioDenoiseLevel::Off => 0.0,
        AudioDenoiseLevel::Light => 0.0035,
        AudioDenoiseLevel::Deep => 0.009,
    };

    if gate > 0.0 {
        for s in samples.iter_mut() {
            if s.abs() < gate {
                *s *= 0.25;
            }
        }
    }

    let peak = samples.iter().fold(0.0_f32, |acc, &x| acc.max(x.abs()));
    if peak > 1e-4 {
        let target_peak = 0.89_f32; // approx -1 dBFS
        let gain = (target_peak / peak).min(4.0);
        for s in samples.iter_mut() {
            *s = (*s * gain).clamp(-1.0, 1.0);
        }
    }

    let fade_in = ((sample_rate as usize * 8) / 1000).min(samples.len() / 4);
    for (i, s) in samples.iter_mut().take(fade_in).enumerate() {
        let ratio = (i as f32) / (fade_in.max(1) as f32);
        *s *= ratio;
    }

    let fade_out = ((sample_rate as usize * 12) / 1000).min(samples.len() / 4);
    let len = samples.len();
    for i in 0..fade_out {
        let ratio = (fade_out - 1 - i) as f32 / (fade_out.max(1) as f32);
        samples[len - fade_out + i] *= ratio;
    }
}

/// Encode mono f32 PCM samples into a standard 16-bit PCM WAV byte buffer.
pub fn encode_wav_pcm16(samples: &[f32], sample_rate: u32) -> Vec<u8> {
    let num_samples = samples.len() as u32;
    let data_bytes = num_samples * 2;
    let riff_size = 36 + data_bytes;

    let mut out = Vec::with_capacity((44 + data_bytes) as usize);
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&riff_size.to_le_bytes());
    out.extend_from_slice(b"WAVE");
    out.extend_from_slice(b"fmt ");
    out.extend_from_slice(&16u32.to_le_bytes()); // PCM chunk size
    out.extend_from_slice(&1u16.to_le_bytes()); // PCM format
    out.extend_from_slice(&1u16.to_le_bytes()); // mono
    out.extend_from_slice(&sample_rate.to_le_bytes());
    out.extend_from_slice(&(sample_rate * 2).to_le_bytes()); // byte rate
    out.extend_from_slice(&2u16.to_le_bytes()); // block align
    out.extend_from_slice(&16u16.to_le_bytes()); // bits per sample
    out.extend_from_slice(b"data");
    out.extend_from_slice(&data_bytes.to_le_bytes());

    for &s in samples {
        let clamped = s.clamp(-1.0, 1.0);
        let v = (clamped * i16::MAX as f32).round() as i16;
        out.extend_from_slice(&v.to_le_bytes());
    }
    out
}

/// Parse sample rate and duration (ms) from a WAV buffer by scanning RIFF subchunks
/// (handles extra metadata chunks like `LIST`/`JUNK` and streaming `0xFFFFFFFF` sizes).
pub fn inspect_wav(bytes: &[u8]) -> (u32, u32) {
    if bytes.len() < 12 || &bytes[0..4] != b"RIFF" || &bytes[8..12] != b"WAVE" {
        return (24_000, 0);
    }

    let mut sample_rate: u32 = 24_000;
    let mut byte_rate: u32 = 0;
    let mut data_bytes: Option<u64> = None;
    let mut offset = 12usize;

    while offset + 8 <= bytes.len() {
        let chunk_id = &bytes[offset..offset + 4];
        let chunk_size = u32::from_le_bytes([
            bytes[offset + 4],
            bytes[offset + 5],
            bytes[offset + 6],
            bytes[offset + 7],
        ]) as usize;
        let payload_start = offset + 8;

        if chunk_id == b"fmt " && payload_start + 12 <= bytes.len() {
            sample_rate = u32::from_le_bytes([
                bytes[payload_start + 4],
                bytes[payload_start + 5],
                bytes[payload_start + 6],
                bytes[payload_start + 7],
            ]);
            byte_rate = u32::from_le_bytes([
                bytes[payload_start + 8],
                bytes[payload_start + 9],
                bytes[payload_start + 10],
                bytes[payload_start + 11],
            ]);
        } else if chunk_id == b"data" {
            let remaining = bytes.len().saturating_sub(payload_start);
            let actual = if chunk_size == u32::MAX as usize || chunk_size > remaining {
                remaining
            } else {
                chunk_size
            };
            data_bytes = Some(actual as u64);
            break;
        }

        // RIFF chunks are word-aligned (padded to even byte boundary).
        let padded = chunk_size.saturating_add(chunk_size & 1);
        offset = match payload_start.checked_add(padded) {
            Some(next) if next > offset => next,
            _ => break,
        };
    }

    let ms = match (byte_rate, data_bytes) {
        (br, Some(db)) if br > 0 => ((db * 1000) / br as u64) as u32,
        _ => 0,
    };
    (sample_rate.max(8_000), ms)
}

/// Decode a PCM16 (or IEEE float32) WAV buffer into mono f32 samples in [-1.0, 1.0] and sample rate.
pub fn decode_wav_pcm16_mono(bytes: &[u8]) -> Result<(Vec<f32>, u32), String> {
    if bytes.len() < 44 || &bytes[0..4] != b"RIFF" || &bytes[8..12] != b"WAVE" {
        return Err("无效的 WAV 文件头".to_string());
    }

    let mut audio_format: u16 = 1;
    let mut channels: u16 = 1;
    let mut sample_rate: u32 = 24_000;
    let mut bits_per_sample: u16 = 16;
    let mut data_slice: Option<&[u8]> = None;

    let mut offset = 12usize;
    while offset + 8 <= bytes.len() {
        let chunk_id = &bytes[offset..offset + 4];
        let chunk_size = u32::from_le_bytes([
            bytes[offset + 4],
            bytes[offset + 5],
            bytes[offset + 6],
            bytes[offset + 7],
        ]) as usize;
        let payload_start = offset + 8;

        if chunk_id == b"fmt " && payload_start + 16 <= bytes.len() {
            audio_format = u16::from_le_bytes([bytes[payload_start], bytes[payload_start + 1]]);
            channels = u16::from_le_bytes([bytes[payload_start + 2], bytes[payload_start + 3]]);
            sample_rate = u32::from_le_bytes([
                bytes[payload_start + 4],
                bytes[payload_start + 5],
                bytes[payload_start + 6],
                bytes[payload_start + 7],
            ]);
            bits_per_sample =
                u16::from_le_bytes([bytes[payload_start + 14], bytes[payload_start + 15]]);
        } else if chunk_id == b"data" {
            let remaining = bytes.len().saturating_sub(payload_start);
            let actual = chunk_size.min(remaining);
            data_slice = Some(&bytes[payload_start..payload_start + actual]);
            break;
        }

        let padded = chunk_size.saturating_add(chunk_size & 1);
        offset = match payload_start.checked_add(padded) {
            Some(next) if next > offset => next,
            _ => break,
        };
    }

    let data = data_slice.ok_or_else(|| "WAV 缺少 data 块".to_string())?;
    let ch = channels.max(1) as usize;

    let samples: Vec<f32> = match (audio_format, bits_per_sample) {
        (1, 16) => {
            let frame_bytes = 2 * ch;
            let num_frames = data.len() / frame_bytes;
            let mut out = Vec::with_capacity(num_frames);
            for f in 0..num_frames {
                let mut sum = 0.0_f32;
                for c in 0..ch {
                    let i = f * frame_bytes + c * 2;
                    let v = i16::from_le_bytes([data[i], data[i + 1]]) as f32 / 32768.0;
                    sum += v;
                }
                out.push(sum / ch as f32);
            }
            out
        }
        (3, 32) => {
            let frame_bytes = 4 * ch;
            let num_frames = data.len() / frame_bytes;
            let mut out = Vec::with_capacity(num_frames);
            for f in 0..num_frames {
                let mut sum = 0.0_f32;
                for c in 0..ch {
                    let i = f * frame_bytes + c * 4;
                    let v = f32::from_le_bytes([data[i], data[i + 1], data[i + 2], data[i + 3]]);
                    sum += v;
                }
                out.push((sum / ch as f32).clamp(-1.0, 1.0));
            }
            out
        }
        _ => {
            return Err(format!(
                "不支持的 WAV 格式 (format={audio_format}, bits={bits_per_sample})"
            ));
        }
    };

    if samples.is_empty() {
        return Err("参考音频采样为空".to_string());
    }
    Ok((samples, sample_rate.max(8_000)))
}
