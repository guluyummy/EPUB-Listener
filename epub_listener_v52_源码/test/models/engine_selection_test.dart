import 'dart:io';

import 'package:epub_listener/models/engine_selection.dart';
import 'package:epub_listener/models/kokoro_model_config.dart';
import 'package:epub_listener/models/tts_api_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  group('EngineSelection', () {
    test('dirForMode 与 activeDir 按模式精确匹配目录并支持清空', () {
      const EngineSelection initial = EngineSelection(
        mode: TtsEngineMode.matcha,
        customDir: '/tmp/custom',
        matchaDir: '/tmp/matcha',
        ttsReady: true,
      );

      expect(initial.dirForMode(TtsEngineMode.matcha), '/tmp/matcha');
      expect(initial.dirForMode(TtsEngineMode.api), isNull);
      expect(initial.activeDir, '/tmp/matcha');

      final EngineSelection cleared = initial.copyWith(clearCustomDir: true);
      expect(cleared.customDir, isNull);
      expect(cleared.activeDir, '/tmp/matcha');

      expect(
        TtsApiConfig.fromJson(const <String, dynamic>{'mode': 'moss'}).mode,
        TtsEngineMode.matcha,
      );
      expect(
        TtsApiConfig.fromJson(const <String, dynamic>{'mode': 'zipvoice'}).mode,
        TtsEngineMode.matcha,
      );
    });

    test('buildConfig 为 Matcha 生成正确的 engineType 与目录，且旧 VITS 配置回退 Matcha',
        () async {
      final TtsApiConfig legacyVits =
          TtsApiConfig.fromJson(const <String, dynamic>{'mode': 'vits'});
      expect(legacyVits.mode, TtsEngineMode.matcha);

      final Directory root = await Directory.systemTemp.createTemp('eng_sel_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });

      final Directory matcha = Directory(p.join(root.path, 'matcha'))
        ..createSync();
      for (final String f in KokoroModelConfig.matchaRequiredFiles) {
        File(p.join(matcha.path, f)).writeAsStringSync('x');
      }
      Directory(p.join(matcha.path, KokoroModelConfig.dataDirName))
          .createSync();

      final EngineSelection sel = EngineSelection(
        mode: TtsEngineMode.matcha,
        matchaDir: matcha.path,
      );

      final KokoroModelConfig? matchaCfg = sel.buildConfig(numThreads: 6);
      expect(matchaCfg, isNotNull);
      expect(matchaCfg!.isMatcha, isTrue);
      expect(matchaCfg.modelDir, matcha.path);
      expect(matchaCfg.numThreads, 6);
      expect(matchaCfg.missingFiles(), isEmpty);
    });
  });
}
