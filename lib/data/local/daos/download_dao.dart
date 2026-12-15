import 'package:sqflite/sqflite.dart';

/// One offline download job: a single chosen quality of one video. The media
/// files themselves live in the app-private downloads directory; this table
/// only tracks state so the queue survives restarts.
class DownloadRecord {
  const DownloadRecord({
    required this.id,
    required this.videoId,
    required this.title,
    required this.channelId,
    required this.channelTitle,
    required this.thumbnailUrl,
    required this.durationSeconds,
    required this.qualityLabel,
    required this.videoPath,
    this.audioPath,
    this.thumbPath,
    this.sizeBytes = 0,
    this.receivedBytes = 0,
    this.totalBytes,
    required this.status,
    this.error,
    required this.createdAt,
    this.completedAt,
  });

  /// `<videoId>@<qualityLabel>` — unique per video+quality.
  final String id;
  final String videoId;
  final String title;
  final String channelId;
  final String channelTitle;
  final String thumbnailUrl;
  final int durationSeconds;
  final String qualityLabel;
  final String videoPath;
  final String? audioPath;
  final String? thumbPath;
  final int sizeBytes;
  final int receivedBytes;
  final int? totalBytes;

  /// queued | downloading | paused | completed | error | cancelled
  final String status;
  final String? error;
  final DateTime createdAt;
  final DateTime? completedAt;

  bool get isCompleted => status == 'completed';
  bool get isActive => status == 'downloading' || status == 'queued';
  double get progress {
    final int? total = totalBytes;
    if (total == null || total <= 0) return 0;
    return (receivedBytes / total).clamp(0, 1).toDouble();
  }

  DownloadRecord copyWith({
    String? videoPath,
    String? audioPath,
    String? thumbPath,
    int? sizeBytes,
    int? receivedBytes,
    int? totalBytes,
    String? status,
    String? error,
    bool clearError = false,
    DateTime? completedAt,
  }) {
    return DownloadRecord(
      id: id,
      videoId: videoId,
      title: title,
      channelId: channelId,
      channelTitle: channelTitle,
      thumbnailUrl: thumbnailUrl,
      durationSeconds: durationSeconds,
      qualityLabel: qualityLabel,
      videoPath: videoPath ?? this.videoPath,
      audioPath: audioPath ?? this.audioPath,
      thumbPath: thumbPath ?? this.thumbPath,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      status: status ?? this.status,
      error: clearError ? null : (error ?? this.error),
      createdAt: createdAt,
      completedAt: completedAt ?? this.completedAt,
    );
  }

  Map<String, Object?> toDb() => <String, Object?>{
    'id': id,
    'video_id': videoId,
    'title': title,
    'channel_id': channelId,
    'channel_title': channelTitle,
    'thumbnail_url': thumbnailUrl,
    'duration_seconds': durationSeconds,
    'quality_label': qualityLabel,
    'video_path': videoPath,
    'audio_path': audioPath,
    'thumb_path': thumbPath,
    'size_bytes': sizeBytes,
    'received_bytes': receivedBytes,
    'total_bytes': totalBytes,
    'status': status,
    'error': error,
    'created_at': createdAt.millisecondsSinceEpoch,
    'completed_at': completedAt?.millisecondsSinceEpoch,
  };

  factory DownloadRecord.fromDb(Map<String, Object?> row) {
    return DownloadRecord(
      id: row['id'] as String,
      videoId: (row['video_id'] as String?) ?? '',
      title: (row['title'] as String?) ?? '',
      channelId: (row['channel_id'] as String?) ?? '',
      channelTitle: (row['channel_title'] as String?) ?? '',
      thumbnailUrl: (row['thumbnail_url'] as String?) ?? '',
      durationSeconds: (row['duration_seconds'] as int?) ?? 0,
      qualityLabel: (row['quality_label'] as String?) ?? '',
      videoPath: (row['video_path'] as String?) ?? '',
      audioPath: row['audio_path'] as String?,
      thumbPath: row['thumb_path'] as String?,
      sizeBytes: (row['size_bytes'] as int?) ?? 0,
      receivedBytes: (row['received_bytes'] as int?) ?? 0,
      totalBytes: row['total_bytes'] as int?,
      status: (row['status'] as String?) ?? 'queued',
      error: row['error'] as String?,
      createdAt: DateTime.fromMillisecondsSinceEpoch((row['created_at'] as int?) ?? 0),
      completedAt: (row['completed_at'] as int?) == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(row['completed_at'] as int),
    );
  }
}

class DownloadDao {
  DownloadDao(this._db);

  final Database _db;

  Future<void> upsert(DownloadRecord record) async {
    await _db.insert(
      'downloads',
      record.toDb(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<DownloadRecord?> get(String id) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'downloads',
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    return rows.isEmpty ? null : DownloadRecord.fromDb(rows.first);
  }

  Future<List<DownloadRecord>> all() async {
    final List<Map<String, Object?>> rows = await _db.query(
      'downloads',
      orderBy: 'created_at DESC',
    );
    return rows.map(DownloadRecord.fromDb).toList(growable: false);
  }

  /// Completed downloads for a video, best (first inserted quality match)
  /// first by creation time.
  Future<List<DownloadRecord>> completedForVideo(String videoId) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'downloads',
      where: 'video_id = ? AND status = ?',
      whereArgs: <Object?>[videoId, 'completed'],
      orderBy: 'created_at DESC',
    );
    return rows.map(DownloadRecord.fromDb).toList(growable: false);
  }

  Future<Set<String>> completedVideoIds() async {
    final List<Map<String, Object?>> rows = await _db.query(
      'downloads',
      columns: <String>['video_id'],
      where: 'status = ?',
      whereArgs: <Object?>['completed'],
      distinct: true,
    );
    return rows.map((Map<String, Object?> row) => row['video_id'] as String).toSet();
  }

  Future<void> delete(String id) async {
    await _db.delete('downloads', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  Future<void> clearAll() async => _db.delete('downloads');

  Future<int> totalSizeBytes() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT COALESCE(SUM(size_bytes), 0) AS s FROM downloads',
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }
}
