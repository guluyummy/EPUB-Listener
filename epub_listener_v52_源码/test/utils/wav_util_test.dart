import 'dart:math' as math;
import 'dart:typed_data';

import 'package:epub_listener/utils/wav_util.dart';
import 'package:flutter_test/flutter_test.dart';

/// 关掉后处理，测纯净的 PCM16 映射。
Uint8List _raw(Float32List samples, int sampleRate) {
  return WavUtil.encodePcm16Mono(
    samples: samples,
    sampleRate: sampleRate,
    denoise: false,
    gain: 1.0,
    dither: false,
    fadeInMs: 0,
    fadeOutMs: 0,
  );
}

int _pcmAt(Uint8List wav, int index) =>
    ByteData.view(wav.buffer).getInt16(44 + index * 2, Endian.little);

double _rmsRange(Uint8List wav, int start, int end) {
  double sumSq = 0;
  for (int i = start; i < end; i++) {
    final double v = _pcmAt(wav, i) / 32768.0;
    sumSq += v * v;
  }
  return math.sqrt(sumSq / (end - start));
}

void main() {
  group('WavUtil 头部', () {
    test('生成合法的 44 字节 WAV 头', () {
      final Float32List samples =
          Float32List.fromList(<double>[0.0, 0.5, -0.5]);
      final Uint8List wav = _raw(samples, 24000);

      expect(wav.length, 44 + 6);
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
      expect(String.fromCharCodes(wav.sublist(12, 16)), 'fmt ');
      expect(String.fromCharCodes(wav.sublist(36, 40)), 'data');
    });

    test('采样率与声道信息写入正确', () {
      final Uint8List wav = _raw(Float32List.fromList(<double>[0.0]), 24000);
      final ByteData view = ByteData.view(wav.buffer);

      expect(view.getUint16(22, Endian.little), 1);
      expect(view.getUint32(24, Endian.little), 24000);
      expect(view.getUint16(34, Endian.little), 16);
    });

    test('空采样抛出异常', () {
      expect(
        () => WavUtil.encodePcm16Mono(
          samples: Float32List(0),
          sampleRate: 24000,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('PCM16 映射', () {
    test('正负满量程映射为 32767 / -32768', () {
      final Uint8List wav = _raw(
        Float32List.fromList(<double>[1.0, -1.0]),
        16000,
      );
      expect(_pcmAt(wav, 0), 32767);
      expect(_pcmAt(wav, 1), -32768);
    });

    test('NaN / Infinity 不写入脏数据', () {
      final Uint8List wav = _raw(
        Float32List.fromList(
            <double>[double.nan, double.infinity, double.negativeInfinity]),
        24000,
      );
      expect(_pcmAt(wav, 0), 0);
      expect(_pcmAt(wav, 1), 0);
      expect(_pcmAt(wav, 2), 0);
    });
  });

  group('防削波增益', () {
    test('默认 0.95 增益把满量程压到 31129', () {
      final Uint8List wav = WavUtil.encodePcm16Mono(
        samples: Float32List.fromList(<double>[1.0]),
        sampleRate: 24000,
        denoise: false,
        dither: false,
        fadeInMs: 0,
        fadeOutMs: 0,
      );
      expect(_pcmAt(wav, 0), 31129);
    });

    test('峰值 1.05 的爆破音不削波', () {
      final Uint8List wav = WavUtil.encodePcm16Mono(
        samples: Float32List.fromList(<double>[1.05, -1.05]),
        sampleRate: 24000,
        denoise: false,
        dither: false,
        fadeInMs: 0,
        fadeOutMs: 0,
      );
      expect(_pcmAt(wav, 0), lessThan(32767));
      expect(_pcmAt(wav, 1), greaterThan(-32768));
    });
  });

  group('头尾淡入淡出', () {
    test('首尾样本衰减到 0，中段保持原幅度', () {
      const int n = 6000;
      final Float32List samples = Float32List(n);
      for (int i = 0; i < n; i++) {
        samples[i] = 0.5;
      }
      final Uint8List wav = WavUtil.encodePcm16Mono(
        samples: samples,
        sampleRate: 24000,
        denoise: false,
        dither: false,
      );

      expect(_pcmAt(wav, 0), 0);
      expect(_pcmAt(wav, n - 1), 0);
      expect(_pcmAt(wav, n ~/ 2), 15564);
    });

    test('超短片段不会因淡出长度超过一半而整段归零', () {
      final Float32List samples = Float32List.fromList(<double>[0.5, 0.5, 0.5]);
      final Uint8List wav = WavUtil.encodePcm16Mono(
        samples: samples,
        sampleRate: 24000,
        denoise: false,
        dither: false,
      );
      expect(_pcmAt(wav, 1).abs(), greaterThan(10000));
    });
  });

  group('TPDF 抖动', () {
    test('静音段不再输出固定 0，而是 ±1 LSB 的三角噪声', () {
      final Float32List silence = Float32List(4000);
      final Uint8List wav = WavUtil.encodePcm16Mono(
        samples: silence,
        sampleRate: 24000,
        denoise: false,
        fadeInMs: 0,
        fadeOutMs: 0,
        random: math.Random(42),
      );

      final Set<int> values = <int>{};
      for (int i = 0; i < 4000; i++) {
        values.add(_pcmAt(wav, i));
      }
      expect(values.every((int v) => v.abs() <= 1), isTrue);
      expect(values.length, greaterThan(1));
    });

    test('可关闭抖动（用于精确断言或排查）', () {
      final Uint8List wav = WavUtil.encodePcm16Mono(
        samples: Float32List(500),
        sampleRate: 24000,
        denoise: false,
        dither: false,
        fadeInMs: 0,
        fadeOutMs: 0,
      );
      expect(_pcmAt(wav, 0), 0);
      expect(_pcmAt(wav, 499), 0);
    });
  });

  group('语音去噪（消除沙沙底噪）', () {
    test('低通滤波大幅衰减 10 kHz 高频嘶声，同时保留 1 kHz 语音基频', () {
      const int sr = 24000;
      const int n = 4800; // 200 ms

      final Float32List lowTone = Float32List(n);
      final Float32List highHiss = Float32List(n);
      for (int i = 0; i < n; i++) {
        lowTone[i] = 0.3 * math.sin(2 * math.pi * 1000 * i / sr);
        highHiss[i] = 0.3 * math.sin(2 * math.pi * 10000 * i / sr);
      }

      final Uint8List wavLow = WavUtil.encodePcm16Mono(
        samples: lowTone,
        sampleRate: sr,
        dither: false,
      );
      final Uint8List wavHigh = WavUtil.encodePcm16Mono(
        samples: highHiss,
        sampleRate: sr,
        dither: false,
      );

      final double rmsLow = _rmsRange(wavLow, 1200, 3600);
      final double rmsHigh = _rmsRange(wavHigh, 1200, 3600);

      // 1 kHz 语音信号基本无损
      expect(rmsLow, greaterThan(0.18));
      // 10 kHz 高频嘶声应被明显衰减（9.5 kHz 低通）
      expect(rmsHigh, lessThan(rmsLow * 0.60));
    });

    test('自适应噪声门限将停顿段底噪压制到接近静音，而语音段完整通过', () {
      const int sr = 24000;
      const int total = 12000; // 500 ms
      final math.Random rng = math.Random(123);
      final Float32List samples = Float32List(total);

      // 前 150ms：-50dB 左右沙沙底噪；中 200ms：正常语音；后 150ms：沙沙底噪
      for (int i = 0; i < total; i++) {
        final double hiss = (rng.nextDouble() * 2 - 1) * 0.003;
        final double voice = (i >= 3600 && i < 8400)
            ? 0.35 * math.sin(2 * math.pi * 440 * i / sr)
            : 0.0;
        samples[i] = voice + hiss;
      }

      final Uint8List wav = WavUtil.encodePcm16Mono(
        samples: samples,
        sampleRate: sr,
        dither: false,
      );

      final double quietHeadRms = _rmsRange(wav, 500, 3000);
      final double voiceRms = _rmsRange(wav, 4200, 7800);
      // 语音在 8400 结束，经过 60ms Hold(1440) + ~60ms Release 后彻底静音
      final double quietTailRms = _rmsRange(wav, 11300, 11900);

      expect(quietHeadRms, lessThan(0.0005));
      expect(quietTailRms, lessThan(0.0005));
      expect(voiceRms, greaterThan(0.20));
    });

    test('DC Blocker 消除音频中的直流偏置', () {
      const int sr = 24000;
      const int n = 9600; // 400 ms
      final Float32List samples = Float32List(n);
      for (int i = 0; i < n; i++) {
        // 语音叠加 0.15 直流偏置
        samples[i] = 0.15 + 0.25 * math.sin(2 * math.pi * 500 * i / sr);
      }

      final Uint8List wav = WavUtil.encodePcm16Mono(
        samples: samples,
        sampleRate: sr,
        dither: false,
      );

      // 后半段均值应接近 0
      double sum = 0;
      for (int i = 4800; i < 8800; i++) {
        sum += _pcmAt(wav, i) / 32768.0;
      }
      final double mean = sum / 4000;
      expect(mean.abs(), lessThan(0.01));
    });

    test('首尾静音裁剪掉 -45 dB 以下空白并按标点保留换气停顿', () {
      const int sr = 24000;
      // 300 ms 首静音 + 200 ms 有效语音 + 400 ms 尾静音 = 900 ms (21600 样本)
      final Float32List samples = Float32List(21600);
      for (int i = 7200; i < 12000; i++) {
        samples[i] = 0.25 * math.sin(2 * math.pi * 600 * i / sr);
      }

      final Uint8List wavSoft = WavUtil.encodePcm16Mono(
        samples: samples,
        sampleRate: sr,
        denoiseLevel: AudioDenoiseLevel.off,
        trimSilence: true,
        trailingPauseMs: WavUtil.trailingPauseMsForText('这是一段测试，'),
        dither: false,
      );
      final Uint8List wavStrong = WavUtil.encodePcm16Mono(
        samples: samples,
        sampleRate: sr,
        denoiseLevel: AudioDenoiseLevel.off,
        trimSilence: true,
        trailingPauseMs: WavUtil.trailingPauseMsForText('这是一段测试。'),
        dither: false,
      );

      final int samplesSoft = (wavSoft.length - 44) ~/ 2;
      final int samplesStrong = (wavStrong.length - 44) ~/ 2;
      // 裁剪后应远小于原始 21600 样本，且强标点比软标点多 70 ms (1680 样本)
      expect(samplesSoft, lessThan(8000));
      expect(samplesStrong - samplesSoft, 1680);
    });
  });
}
