/// 断点续听进度模型。
class PlaybackProgress {
  const PlaybackProgress({
    required this.bookId,
    required this.chapterIndex,
    required this.sentenceIndex,
    this.speed = 1.0,
    this.speakerId = 0,
    this.updatedAt,
  });

  final String bookId;
  final int chapterIndex;
  final int sentenceIndex;
  final double speed;
  final int speakerId;
  final int? updatedAt;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'bookId': bookId,
        'chapterIndex': chapterIndex,
        'sentenceIndex': sentenceIndex,
        'speed': speed,
        'speakerId': speakerId,
        'updatedAt': updatedAt,
      };

  factory PlaybackProgress.fromJson(Map<String, dynamic> json) {
    return PlaybackProgress(
      bookId: json['bookId'] as String? ?? '',
      chapterIndex: json['chapterIndex'] as int? ?? 0,
      sentenceIndex: json['sentenceIndex'] as int? ?? 0,
      speed: (json['speed'] as num?)?.toDouble() ?? 1.0,
      speakerId: json['speakerId'] as int? ?? 0,
      updatedAt: json['updatedAt'] as int?,
    );
  }

  PlaybackProgress copyWith({
    int? chapterIndex,
    int? sentenceIndex,
    double? speed,
    int? speakerId,
    int? updatedAt,
  }) {
    return PlaybackProgress(
      bookId: bookId,
      chapterIndex: chapterIndex ?? this.chapterIndex,
      sentenceIndex: sentenceIndex ?? this.sentenceIndex,
      speed: speed ?? this.speed,
      speakerId: speakerId ?? this.speakerId,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
