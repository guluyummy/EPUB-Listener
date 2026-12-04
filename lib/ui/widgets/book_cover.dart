import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:epubx/epubx.dart' as epubx;
import 'package:material_ui/material_ui.dart';

/// 书籍封面缩略图：优先异步提取 EPUB 内置封面，缺失或 TXT 时退回基于书名哈希的 M3 Tonal 首字封面。
class BookCover extends StatefulWidget {
  const BookCover({
    super.key,
    required this.filePath,
    required this.title,
    this.width,
    this.height,
    this.borderRadius = 12.0,
  });

  final String filePath;
  final String title;
  final double? width;
  final double? height;
  final double borderRadius;

  static const int _maxMemoryCacheEntries = 60;
  static final Map<String, Uint8List?> _memoryCache = <String, Uint8List?>{};
  static final Map<String, Future<Uint8List?>> _pending =
      <String, Future<Uint8List?>>{};

  static void _putCache(String key, Uint8List? bytes) {
    _memoryCache.remove(key);
    _memoryCache[key] = bytes;
    if (_memoryCache.length > _maxMemoryCacheEntries) {
      _memoryCache.remove(_memoryCache.keys.first);
    }
  }

  static Future<Uint8List?> _loadCoverBytes(String filePath) {
    if (_memoryCache.containsKey(filePath)) {
      return Future<Uint8List?>.value(_memoryCache[filePath]);
    }
    return _pending.putIfAbsent(filePath, () async {
      try {
        final Uint8List? bytes = await _extractEpubCover(filePath);
        _putCache(filePath, bytes);
        return bytes;
      } catch (_) {
        _putCache(filePath, null);
        return null;
      } finally {
        _pending.remove(filePath);
      }
    });
  }

  static Future<Uint8List?> _extractEpubCover(String filePath) async {
    if (!filePath.toLowerCase().endsWith('.epub')) return null;
    final File file = File(filePath);
    if (!await file.exists()) return null;

    return Isolate.run(() async {
      final Uint8List raw = await File(filePath).readAsBytes();
      final epubx.EpubBookRef bookRef = await epubx.EpubReader.openBook(raw);
      final Map<String, dynamic>? images = bookRef.Content?.Images;
      if (images == null || images.isEmpty) return null;

      String? coverHref;
      final List<dynamic>? metaItems =
          bookRef.Schema?.Package?.Metadata?.MetaItems;
      if (metaItems != null) {
        for (final dynamic meta in metaItems) {
          if (((meta.Name as String?) ?? '').toLowerCase() == 'cover' &&
              ((meta.Content as String?) ?? '').isNotEmpty) {
            final String coverId = meta.Content as String;
            final List<epubx.EpubManifestItem>? items =
                bookRef.Schema?.Package?.Manifest?.Items;
            if (items != null) {
              for (final epubx.EpubManifestItem item in items) {
                if (item.Id == coverId) {
                  coverHref = item.Href;
                  break;
                }
              }
            }
            if (coverHref != null) break;
          }
        }
      }

      if (coverHref == null) {
        final List<epubx.EpubManifestItem>? items =
            bookRef.Schema?.Package?.Manifest?.Items;
        if (items != null) {
          for (final epubx.EpubManifestItem item in items) {
            final String props = (item.Properties ?? '').toLowerCase();
            final String id = (item.Id ?? '').toLowerCase();
            final String media = (item.MediaType ?? '').toLowerCase();
            if (media.startsWith('image/') &&
                (props.contains('cover-image') || id.contains('cover'))) {
              coverHref = item.Href;
              break;
            }
          }
        }
      }

      dynamic matched;
      if (coverHref != null) {
        final String target = coverHref.toLowerCase();
        for (final MapEntry<String, dynamic> entry in images.entries) {
          final String key = entry.key.toLowerCase();
          if (key == target ||
              key.endsWith('/$target') ||
              target.endsWith('/$key')) {
            matched = entry.value;
            break;
          }
        }
      }

      matched ??= images.entries
          .where((MapEntry<String, dynamic> e) =>
              e.key.toLowerCase().contains('cover'))
          .map((MapEntry<String, dynamic> e) => e.value)
          .firstOrNull;

      if (matched == null) return null;
      final List<int> content =
          await (matched.readContentAsBytes() as Future<List<int>>);
      return content.isEmpty ? null : Uint8List.fromList(content);
    });
  }

  @override
  State<BookCover> createState() => _BookCoverState();
}

class _BookCoverState extends State<BookCover> {
  Uint8List? _coverBytes;

  @override
  void initState() {
    super.initState();
    _resolveCover();
  }

  @override
  void didUpdateWidget(covariant BookCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      _coverBytes = null;
      _resolveCover();
    }
  }

  Future<void> _resolveCover() async {
    final Uint8List? bytes = await BookCover._loadCoverBytes(widget.filePath);
    if (!mounted || bytes == null) return;
    setState(() => _coverBytes = bytes);
  }

  @override
  Widget build(BuildContext context) {
    final Uint8List? bytes = _coverBytes;
    final double dpr = MediaQuery.devicePixelRatioOf(context);
    final int decodeWidth =
        ((widget.width ?? 160.0) * dpr).round().clamp(64, 512);
    final Widget content = bytes != null
        ? Image.memory(
            bytes,
            fit: BoxFit.cover,
            cacheWidth: decodeWidth,
            gaplessPlayback: true,
            errorBuilder: (BuildContext context, Object _, StackTrace? __) =>
                _TonalLetterCover(title: widget.title),
          )
        : _TonalLetterCover(title: widget.title);

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: content,
      ),
    );
  }
}

class _TonalLetterCover extends StatelessWidget {
  const _TonalLetterCover({required this.title});

  final String title;

  static const List<Color> _seedColors = <Color>[
    Color(0xFF4A6360),
    Color(0xFF3B5BA9),
    Color(0xFF3E6B48),
    Color(0xFF8C5327),
    Color(0xFF6B4E8E),
    Color(0xFFA63D40),
    Color(0xFF1E7898),
    Color(0xFF6D4C41),
  ];

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool isDark = theme.brightness == Brightness.dark;
    final int idx = title.hashCode.abs() % _seedColors.length;
    final Color base = _seedColors[idx];
    final Color bg = isDark
        ? theme.colorScheme.surfaceContainerHigh
        : Color.lerp(theme.colorScheme.surfaceContainerHighest, base, 0.16)!;
    final Color fg = isDark
        ? const Color(0xFFD0D3D9)
        : Color.lerp(theme.colorScheme.onSurface, base, 0.65)!;

    final String trimmed = title.trim();
    final String firstChar = trimmed.isEmpty
        ? '书'
        : String.fromCharCode(trimmed.runes.first).toUpperCase();

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double shortSide = constraints.biggest.shortestSide;
        final double fontSize = (shortSide * 0.42).clamp(20.0, 48.0);
        return Container(
          decoration: BoxDecoration(
            color: bg,
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            firstChar,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              color: fg,
              letterSpacing: 1,
            ),
          ),
        );
      },
    );
  }
}
