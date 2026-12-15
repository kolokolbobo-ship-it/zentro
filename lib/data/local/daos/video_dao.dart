import 'package:sqflite/sqflite.dart';

import '../../youtube/models.dart';

class VideoDao {
  VideoDao(this._db);

  final Database _db;

  static const String _upsertSql = '''
    INSERT INTO videos (
      id, title, description, channel_id, channel_title, published_at,
      thumbnail_url, duration_seconds, view_count, like_count, category_id,
      is_short, updated_at
    ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT(id) DO UPDATE SET
      title = excluded.title,
      description = excluded.description,
      channel_id = excluded.channel_id,
      channel_title = excluded.channel_title,
      published_at = excluded.published_at,
      thumbnail_url = excluded.thumbnail_url,
      duration_seconds = excluded.duration_seconds,
      view_count = excluded.view_count,
      like_count = excluded.like_count,
      category_id = excluded.category_id,
      is_short = excluded.is_short,
      updated_at = excluded.updated_at
  ''';

  List<Object?> _args(Video video) {
    final Map<String, Object?> row = video.toDb();
    return <Object?>[
      row['id'],
      row['title'],
      row['description'],
      row['channel_id'],
      row['channel_title'],
      row['published_at'],
      row['thumbnail_url'],
      row['duration_seconds'],
      row['view_count'],
      row['like_count'],
      row['category_id'],
      row['is_short'],
      row['updated_at'],
    ];
  }

  Future<void> upsert(Video video) async {
    if (video.id.isEmpty) return;
    await _db.rawInsert(_upsertSql, _args(video));
  }

  Future<void> upsertAll(Iterable<Video> videos) async {
    final List<Video> valid = videos.where((Video value) => value.id.isNotEmpty).toList(growable: false);
    if (valid.isEmpty) return;
    await _db.transaction((Transaction txn) async {
      final Batch batch = txn.batch();
      for (final Video video in valid) {
        batch.rawInsert(_upsertSql, _args(video));
      }
      await batch.commit(noResult: true);
    });
  }

  Future<Video?> get(String id) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'videos',
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    return rows.isEmpty ? null : Video.fromDb(rows.first);
  }

  Future<List<Video>> getMany(List<String> ids) async {
    if (ids.isEmpty) return const <Video>[];
    final List<String> unique = ids.toSet().toList(growable: false);
    final String placeholders = List<String>.filled(unique.length, '?').join(',');
    final List<Map<String, Object?>> rows = await _db.query(
      'videos',
      where: 'id IN ($placeholders)',
      whereArgs: unique,
    );
    final Map<String, Video> byId = <String, Video>{
      for (final Map<String, Object?> row in rows) (row['id'] as String): Video.fromDb(row),
    };
    return <Video>[
      for (final String id in ids)
        if (byId[id] != null) byId[id]!,
    ];
  }

  Future<bool> exists(String id) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'videos',
      columns: <String>['id'],
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> recordWatchStart(Video video, {Duration position = Duration.zero}) async {
    await upsert(video);
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _db.rawInsert(
      '''
      INSERT INTO history (video_id, position_ms, duration_ms, play_count, watched_at)
      VALUES (?, ?, ?, 1, ?)
      ON CONFLICT(video_id) DO UPDATE SET
        position_ms = excluded.position_ms,
        duration_ms = MAX(history.duration_ms, excluded.duration_ms),
        play_count = history.play_count + 1,
        watched_at = excluded.watched_at
      ''',
      <Object?>[video.id, position.inMilliseconds, video.duration.inMilliseconds, now],
    );
  }

  Future<void> updateProgress(
    String videoId,
    Duration position,
    Duration duration,
  ) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    final int updated = await _db.rawUpdate(
      '''
      UPDATE history
      SET position_ms = ?, duration_ms = MAX(duration_ms, ?), watched_at = ?
      WHERE video_id = ?
      ''',
      <Object?>[position.inMilliseconds, duration.inMilliseconds, now, videoId],
    );
    if (updated == 0) {
      await _db.rawInsert(
        '''
        INSERT OR IGNORE INTO history (video_id, position_ms, duration_ms, watched_at)
        VALUES (?, ?, ?, ?)
        ''',
        <Object?>[videoId, position.inMilliseconds, duration.inMilliseconds, now],
      );
    }
  }

  Future<Duration?> resumePosition(String videoId) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'history',
      columns: <String>['position_ms', 'duration_ms'],
      where: 'video_id = ?',
      whereArgs: <Object?>[videoId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final int position = (rows.first['position_ms'] as int?) ?? 0;
    final int duration = (rows.first['duration_ms'] as int?) ?? 0;
    if (position < 5000) return null;
    if (duration > 0 && position > duration * 0.95) return null;
    return Duration(milliseconds: position);
  }

  Future<List<HistoryEntry>> history({int limit = 100, int offset = 0}) async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      '''
      SELECT v.*, h.position_ms, h.duration_ms, h.play_count, h.watched_at
      FROM history h
      JOIN videos v ON v.id = h.video_id
      ORDER BY h.watched_at DESC
      LIMIT ? OFFSET ?
      ''',
      <Object?>[limit, offset],
    );
    return rows.map(_historyFromRow).toList(growable: false);
  }

  Future<List<HistoryEntry>> continueWatching({int limit = 12}) async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      '''
      SELECT v.*, h.position_ms, h.duration_ms, h.play_count, h.watched_at
      FROM history h
      JOIN videos v ON v.id = h.video_id
      WHERE h.position_ms >= 10000
        AND (h.duration_ms = 0 OR h.position_ms < h.duration_ms * 0.95)
      ORDER BY h.watched_at DESC
      LIMIT ?
      ''',
      <Object?>[limit],
    );
    return rows.map(_historyFromRow).toList(growable: false);
  }

  HistoryEntry _historyFromRow(Map<String, Object?> row) {
    return HistoryEntry(
      video: Video.fromDb(row),
      position: Duration(milliseconds: (row['position_ms'] as int?) ?? 0),
      duration: Duration(milliseconds: (row['duration_ms'] as int?) ?? 0),
      playCount: (row['play_count'] as int?) ?? 1,
      watchedAt: DateTime.fromMillisecondsSinceEpoch((row['watched_at'] as int?) ?? 0),
    );
  }

  Future<void> removeHistory(String videoId) async {
    await _db.delete('history', where: 'video_id = ?', whereArgs: <Object?>[videoId]);
  }

  Future<void> clearHistory() async {
    await _db.delete('history');
  }

  Future<int> historyCount() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery('SELECT COUNT(*) AS c FROM history');
    return Sqflite.firstIntValue(rows) ?? 0;
  }
}
