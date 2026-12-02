import 'dart:math' as math;
import 'dart:typed_data';

/// 音频去噪处理档位。
enum AudioDenoiseLevel {
  /// 关闭去噪：保留原始 Kokoro 输出（仅做统一增益、头尾淡入淡出与抖动）。
  off,

  /// 轻度去嘶声：去直流 + 7.5 kHz 低通滤波，不启用噪声门，保留字间气声与连读。
  light,

  /// 深度降噪：去直流 + 7.5 kHz 低通 + 自适应噪声门，压制句间底噪。
  deep,
}

/// 纯 Dart WAV 文件头封装（PCM 16-bit mono）+ 语音去噪后处理。
///
/// 说明：sherpa_onnx 自带的 writeWave 依赖原生库，某些测试环境不可用；
/// 本工具提供纯 Dart 实现作为兜底，便于单测与跨平台一致行为。
///
/// 针对 Kokoro INT8 输出「沙沙/嘶嘶」底噪的五重处理：
/// 1. **DC Blocker（55 Hz 一阶高通）**：消除模型输出的直流偏置与超低频杂音。
/// 2. **高频嘶声抑制（7.5 kHz 二阶 Butterworth 低通）**：24 kHz 采样率下
///    8~12 kHz 几乎全是 INT8 声码器的高频量化嘶声，低通可将其大幅压低而不伤人声。
/// 3. **自适应平滑噪声门限**：用中心 8 ms 滑动平均包络 + 滞回门限 + 50 ms Hold +
///    平滑 Attack/Release，将停顿、气口、句首句尾的残余底噪安静地压至 0。
/// 4. **0.95 安全增益 + 头尾淡入淡出**：避免爆破音削波与边界瞬态咔哒声。
/// 5. **TPDF 抖动**：±1 LSB 三角分布抖动，消除 16-bit 量化台阶相关失真。
class WavUtil {
  WavUtil._();

  /// 默认安全增益（≈ -0.45 dB），为 >1.0 的峰值留余量。
  static const double defaultGain = 0.95;

  /// 默认淡入时长（毫秒）。
  static const int defaultFadeInMs = 5;

  /// 默认淡出时长（毫秒）。句尾静音段常带模型残余噪声，淡出稍长一点更干净。
  static const int defaultFadeOutMs = 12;

  /// 高频嘶声抑制截止频率（Hz）。
  static const double _lowPassCutoffHz = 9500.0;

  /// 直流阻塞高通截止频率（Hz）。
  static const double _dcBlockCutoffHz = 55.0;

  /// 噪声门限开启/关闭阈值（线性幅度，约 -47 dB / -54 dB，避免误伤轻声字尾）。
  static const double _gateOpenThreshold = 0.0045;
  static const double _gateCloseThreshold = 0.0020;

  /// 首尾静音裁剪阈值（-45 dB，线性幅度 10^(-45/20) ≈ 0.005623）。
  static const double _silenceTrimThreshold = 0.005623;

  /// 根据句子结尾标点计算应保留的自然换气停顿时长（毫秒）。
  ///
  /// - 强标点（`。！？!?；;`）保留 135 ms（120~150 ms）；
  /// - 软标点（`，、：,`）或其它结尾保留 65 ms（50~80 ms）。
  static const String _trailingClosers = '”’」』）)】]》>"\'';

  static int trailingPauseMsForText(String text) {
    final String trimmed = text.trimRight();
    if (trimmed.isEmpty) return 65;
    final List<int> runes = trimmed.runes.toList(growable: false);
    int idx = runes.length - 1;
    while (idx >= 0 &&
        _trailingClosers.contains(String.fromCharCode(runes[idx]))) {
      idx--;
    }
    if (idx < 0) return 65;
    final String last = String.fromCharCode(runes[idx]);
    if ('。！？!?；;…'.contains(last)) return 135;
    return 65;
  }

  /// 把 Float32 采样（[-1,1]）编码为带 44 字节头的 PCM16 WAV 字节。
  ///
  /// [denoise] 是否开启语音去噪流水线（向后兼容开关，未指定 [denoiseLevel] 时生效）。
  /// [denoiseLevel] 3 档去噪强度（off / light / deep），优先级高于 [denoise]。
  /// [trimSilence] 是否裁剪首尾低于 -45 dB 的静音并按 [trailingPauseMs] 保留换气。
  /// [trailingPauseMs] 裁剪后句尾保留的静音时长（毫秒）。
  /// [gain] 统一增益（默认 0.95，防削波）。
  /// [dither] 是否加 TPDF 抖动（默认开）。
  /// [fadeInMs] / [fadeOutMs] 头尾线性淡入淡出时长，0 表示关闭。
  /// [random] 仅用于测试注入可复现的随机源。
  static Uint8List encodePcm16Mono({
    required Float32List samples,
    required int sampleRate,
    bool denoise = true,
    AudioDenoiseLevel? denoiseLevel,
    bool trimSilence = false,
    int trailingPauseMs = 0,
    double gain = defaultGain,
    bool dither = true,
    int fadeInMs = defaultFadeInMs,
    int fadeOutMs = defaultFadeOutMs,
    math.Random? random,
  }) {
    if (samples.isEmpty) {
      throw ArgumentError.value(samples, 'samples', '采样不能为空');
    }
    if (sampleRate <= 0) {
      throw ArgumentError.value(sampleRate, 'sampleRate', '采样率必须为正数');
    }

    Float64List buf = _sanitizeAndCopy(samples);
    final AudioDenoiseLevel effectiveLevel = denoiseLevel ??
        (denoise ? AudioDenoiseLevel.deep : AudioDenoiseLevel.off);

    if (effectiveLevel != AudioDenoiseLevel.off && buf.length >= 4) {
      _applyDcBlocker(buf, sampleRate);
      _applyLowPass(buf, sampleRate, _lowPassCutoffHz);
      if (effectiveLevel == AudioDenoiseLevel.deep) {
        _applyNoiseGate(buf, sampleRate);
      }
    }

    if (trimSilence && buf.length >= 4) {
      buf = _trimLeadingTrailingSilence(buf, sampleRate, trailingPauseMs);
    }

    final int total = buf.length;

    final int dataSize = total * 2;
    final Uint8List wav = Uint8List(44 + dataSize);
    final ByteData view = ByteData.view(wav.buffer);
    _writeWavHeader(view, sampleRate, dataSize);

    // 淡入淡出长度不能超过总长的一半，否则短句会被整段压掉。
    final int fadeIn = _fadeSamples(sampleRate, fadeInMs, total);
    final int fadeOut = _fadeSamples(sampleRate, fadeOutMs, total);
    final math.Random rng = random ?? math.Random();

    int offset = 44;
    for (int i = 0; i < total; i++) {
      double value = buf[i] * gain;

      if (fadeIn > 0 && i < fadeIn) {
        value *= i / fadeIn;
      } else if (fadeOut > 0 && i >= total - fadeOut) {
        value *= (total - 1 - i) / fadeOut;
      }

      // 正负半轴不对称缩放是 PCM16 的标准做法：[-1,1] → [-32768,32767]。
      final double scaled = value < 0 ? value * 32768 : value * 32767;
      final double noise = dither ? rng.nextDouble() - rng.nextDouble() : 0.0;

      final int pcm = (scaled + noise).round().clamp(-32768, 32767);
      view.setInt16(offset, pcm, Endian.little);
      offset += 2;
    }
    return wav;
  }

  /// 复制并清洗脏数据（NaN/Infinity 置 0）。
  static Float64List _sanitizeAndCopy(Float32List samples) {
    final Float64List buf = Float64List(samples.length);
    for (int i = 0; i < samples.length; i++) {
      final double v = samples[i];
      buf[i] = v.isFinite ? v : 0.0;
    }
    return buf;
  }

  /// 一阶 IIR 高通滤波器（DC Blocker），消除直流偏置与超低频杂音。
  static void _applyDcBlocker(Float64List buf, int sampleRate) {
    final double r = (1.0 - (2.0 * math.pi * _dcBlockCutoffHz) / sampleRate)
        .clamp(0.9, 0.999);
    double prevX = 0.0;
    double prevY = 0.0;
    for (int i = 0; i < buf.length; i++) {
      final double x = buf[i];
      final double y = x - prevX + r * prevY;
      prevX = x;
      prevY = y;
      buf[i] = y;
    }
  }

  /// 二阶 Butterworth 低通滤波器（12 dB/oct），抑制高频量化嘶声。
  static void _applyLowPass(
    Float64List buf,
    int sampleRate,
    double cutoffHz,
  ) {
    final double fc = math.min(cutoffHz, sampleRate * 0.42);
    if (fc <= 0) return;

    final double omega = 2.0 * math.pi * fc / sampleRate;
    final double cosW = math.cos(omega);
    final double sinW = math.sin(omega);
    const double q = 0.7071067811865476; // 1 / sqrt(2)
    final double alpha = sinW / (2.0 * q);

    final double a0 = 1.0 + alpha;
    final double b0 = ((1.0 - cosW) / 2.0) / a0;
    final double b1 = (1.0 - cosW) / a0;
    final double b2 = b0;
    final double a1 = (-2.0 * cosW) / a0;
    final double a2 = (1.0 - alpha) / a0;

    double x1 = 0.0, x2 = 0.0;
    double y1 = 0.0, y2 = 0.0;
    for (int i = 0; i < buf.length; i++) {
      final double x0 = buf[i];
      final double y0 = b0 * x0 + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
      x2 = x1;
      x1 = x0;
      y2 = y1;
      y1 = y0;
      buf[i] = y0;
    }
  }

  /// 自适应平滑噪声门限：压制停顿、气口、句首句尾的沙沙底噪。
  ///
  /// 使用 8 ms 中心滑动平均包络（天然自带 4 ms look-ahead，不吃字头），
  /// 配合滞回双门限、50 ms Hold 与平滑 Attack/Release，避免硬切咔哒声。
  static void _applyNoiseGate(Float64List buf, int sampleRate) {
    final int total = buf.length;
    final int halfWin = math.max(1, (sampleRate * 0.004).round()); // ±4 ms

    // 前缀和 O(N) 计算中心滑动平均绝对幅度。
    final Float64List prefix = Float64List(total + 1);
    for (int i = 0; i < total; i++) {
      prefix[i + 1] = prefix[i] + buf[i].abs();
    }

    final int holdSamples = math.max(1, (sampleRate * 0.060).round()); // 60 ms
    final double attackCoeff =
        1.0 - math.exp(-1.0 / math.max(1.0, sampleRate * 0.005)); // 5 ms
    final double releaseCoeff =
        1.0 - math.exp(-1.0 / math.max(1.0, sampleRate * 0.040)); // 40 ms

    bool gateOpen = false;
    int holdCounter = 0;
    double gateGain = 0.0;

    for (int i = 0; i < total; i++) {
      final int left = math.max(0, i - halfWin);
      final int right = math.min(total, i + halfWin + 1);
      final double env = (prefix[right] - prefix[left]) / (right - left);

      if (env >= _gateOpenThreshold) {
        gateOpen = true;
        holdCounter = holdSamples;
      } else if (env < _gateCloseThreshold) {
        if (holdCounter > 0) {
          holdCounter--;
        } else {
          gateOpen = false;
        }
      } else if (gateOpen) {
        holdCounter = holdSamples;
      }

      final double target = gateOpen ? 1.0 : 0.0;
      final double coeff = target > gateGain ? attackCoeff : releaseCoeff;
      gateGain += coeff * (target - gateGain);
      buf[i] *= gateGain;
    }
  }

  static Float64List _trimLeadingTrailingSilence(
    Float64List buf,
    int sampleRate,
    int trailingPauseMs,
  ) {
    int first = -1;
    int last = -1;
    for (int i = 0; i < buf.length; i++) {
      if (buf[i].abs() >= _silenceTrimThreshold) {
        first = i;
        break;
      }
    }
    if (first < 0) return buf;
    for (int i = buf.length - 1; i >= first; i--) {
      if (buf[i].abs() >= _silenceTrimThreshold) {
        last = i;
        break;
      }
    }

    final int leadPad = (sampleRate * 5 ~/ 1000).clamp(0, first);
    final int start = first - leadPad;
    final int speechLen = last - start + 1;
    final int pauseSamples =
        trailingPauseMs > 0 ? (sampleRate * trailingPauseMs ~/ 1000) : 0;

    final Float64List out = Float64List(speechLen + pauseSamples);
    out.setRange(0, speechLen, buf, start);
    return out;
  }

  static void _writeWavHeader(ByteData view, int sampleRate, int dataSize) {
    _writeAscii(view, 0, 'RIFF');
    view.setUint32(4, 36 + dataSize, Endian.little);
    _writeAscii(view, 8, 'WAVE');
    _writeAscii(view, 12, 'fmt ');
    view.setUint32(16, 16, Endian.little);
    view.setUint16(20, 1, Endian.little); // PCM format
    view.setUint16(22, 1, Endian.little); // mono
    view.setUint32(24, sampleRate, Endian.little);
    view.setUint32(28, sampleRate * 2, Endian.little); // byte rate
    view.setUint16(32, 2, Endian.little); // block align
    view.setUint16(34, 16, Endian.little); // bits per sample
    _writeAscii(view, 36, 'data');
    view.setUint32(40, dataSize, Endian.little);
  }

  static int _fadeSamples(int sampleRate, int fadeMs, int total) {
    if (fadeMs <= 0) return 0;
    final int requested = sampleRate * fadeMs ~/ 1000;
    final int maxAllowed = total ~/ 2;
    return math.min(requested, maxAllowed);
  }

  static void _writeAscii(ByteData view, int offset, String text) {
    for (int i = 0; i < text.length; i++) {
      view.setUint8(offset + i, text.codeUnitAt(i));
    }
  }
}
