import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../utils/path_util.dart';

/// Output-affecting synthesis parameters, shared by writes and disk scans.
typedef AudioCacheProfile = ({
  String engine,
  int speaker,
  double speed,
  List<String> variant,
  String extension,
});

class WavCacheNaming {
  WavCacheNaming._();

  static Future<Directory> directory() => PathUtil.ttsCacheDir(subDir: 'wav');

  // Accept previous local and online cache names for cleanup as well.
  static RegExp bookPattern(String bookId) => RegExp(
        '^${RegExp.escape(PathUtil.sanitize(bookId))}_(\\d+)_(\\d+)_(?:api_)?[0-9a-f]+\\.(?:wav|mp3)\$',
      );

  static bool isAudioFile(String path) => RegExp(
        r'_[0-9]+_[0-9]+_(?:api_)?[0-9a-f]+\.(?:wav|mp3)$',
      ).hasMatch(p.basename(path));

  static String fileNameOf({
    required String bookId,
    required int chapterIndex,
    required int sentenceIndex,
    required String text,
    required AudioCacheProfile profile,
  }) {
    final String hash = sha256
        .convert(utf8.encode(jsonEncode([
          profile.engine,
          profile.speaker,
          profile.speed,
          profile.variant,
          text,
        ])))
        .toString();
    return '${PathUtil.sanitize(bookId)}_${chapterIndex}_${sentenceIndex}_$hash.${profile.extension}';
  }

  static Future<String?> findAudio(String path,
      {bool allowAlternate = false}) async {
    final paths = <String>[
      path,
      if (allowAlternate)
        p.setExtension(path, path.endsWith('.wav') ? '.mp3' : '.wav'),
    ];
    for (final candidate in paths) {
      try {
        final FileStat stat = await File(candidate).stat();
        if (stat.type == FileSystemEntityType.file &&
            stat.size > (candidate.endsWith('.wav') ? 44 : 64)) {
          return candidate;
        }
      } on FileSystemException {
        // A concurrent cache cleanup can remove the candidate.
      }
    }
    return null;
  }

  static Future<void> writeAudio(File file, List<int> bytes) async {
    final Directory staging = await file.parent.createTemp('.audio-');
    try {
      final File temp = File(p.join(staging.path, 'audio'));
      await temp.writeAsBytes(bytes);
      await temp.rename(file.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }
}
