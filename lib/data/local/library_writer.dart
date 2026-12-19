import 'package:sqflite/sqflite.dart';

import '../import_control.dart';

/// Bulk library writes shared by the YouTube import and Zentro Code.
///
/// Every method adds to what is there and never takes anything away: an empty
/// field may be filled in, a later date or a higher count may win, but nothing
/// the user already has is overwritten. Running the same import twice gives
/// the same library. All calls must use one transaction, so cancelling rolls
/// everything back.
///
/// No `ON CONFLICT … DO UPDATE`: Android 10 ships SQLite 3.22, which predates it.
class LibraryWriter {
  LibraryWriter(this._db, {required this.cancel, this.onRows});

  final DatabaseExecutor _db;
  final ImportCancelToken cancel;

  /// Called with the number of rows written since the last call.
  final void Function(int rows)? onRows;

  static const int _batchSize = 400;

  Future<void> _run<T>(Iterable<T> rows, void Function(Batch batch, T row) add) async {
    Batch batch = _db.batch();
    int pending = 0;
    Future<void> flush() async {
      cancel.throwIfCancelled();
      if (pending == 0) return;
      await batch.commit(noResult: true);
      onRows?.call(pending);
      batch = _db.batch();
      pending = 0;
    }

    for (final T row in rows) {
      add(batch, row);
      if (++pending >= _batchSize) await flush();
    }
    await flush();
  }

  Future<void> videos(Iterable<VideoRow> rows) {
    final int now = DateTime.now().millisecondsSinceEpoch;
    return _run(rows, (Batch batch, VideoRow v) {
      batch.rawInsert(
        '''
        INSERT OR IGNORE INTO videos (
          id, title, channel_id, channel_title, published_at, thumbnail_url,
          duration_seconds, view_count, category_id, is_short, updated_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ''',
        <Object?>[
          v.id, v.title, v.channelId, v.channelTitle, v.publishedAt, v.thumbnail,
          v.durationSeconds, v.viewCount, v.categoryId, v.isShort ? 1 : 0, now,
        ],
      );
      batch.rawUpdate(
        '''
        UPDATE videos SET
          title = CASE WHEN title = '' THEN ? ELSE title END,
          channel_title = CASE WHEN channel_id = '' THEN ? ELSE channel_title END,
          channel_id = CASE WHEN channel_id = '' THEN ? ELSE channel_id END,
          thumbnail_url = CASE WHEN thumbnail_url = '' THEN ? ELSE thumbnail_url END,
          category_id = COALESCE(category_id, ?)
        WHERE id = ?
        ''',
        <Object?>[v.title, v.channelTitle, v.channelId, v.thumbnail, v.categoryId, v.id],
      );
    });
  }

  Future<void> channels(Iterable<ChannelRow> rows) {
    final int now = DateTime.now().millisecondsSinceEpoch;
    return _run(rows, (Batch batch, ChannelRow c) {
      batch.rawInsert(
        'INSERT OR IGNORE INTO channels (id, title, avatar_url, subscriber_count, updated_at) VALUES (?, ?, ?, ?, ?)',
        <Object?>[c.id, c.title, c.avatar, c.subscriberCount, now],
      );
      batch.rawUpdate(
        '''
        UPDATE channels SET
          title = CASE WHEN title = '' THEN ? ELSE title END,
          avatar_url = CASE WHEN avatar_url = '' THEN ? ELSE avatar_url END
        WHERE id = ?
        ''',
        <Object?>[c.title, c.avatar, c.id],
      );
    });
  }

  Future<void> history(Iterable<HistoryRow> rows) {
    return _run(rows, (Batch batch, HistoryRow h) {
      batch.rawInsert(
        'INSERT OR IGNORE INTO history (video_id, position_ms, duration_ms, play_count, watched_at) '
        'VALUES (?, ?, ?, ?, ?)',
        <Object?>[h.videoId, h.positionMs, h.durationMs, h.playCount, h.watchedAt],
      );
      // The position belongs to whichever side watched last, and an import
      // without positions must not erase one.
      batch.rawUpdate(
        '''
        UPDATE history SET
          position_ms = CASE WHEN ? > watched_at AND ? > 0 THEN ? ELSE position_ms END,
          duration_ms = MAX(duration_ms, ?),
          play_count = MAX(play_count, ?),
          watched_at = MAX(watched_at, ?)
        WHERE video_id = ?
        ''',
        <Object?>[
          h.watchedAt, h.durationMs, h.positionMs, h.durationMs, h.playCount, h.watchedAt, h.videoId,
        ],
      );
    });
  }

  /// `likes`, `favorites` or `subscriptions`: an id and when it was added.
  Future<void> marks(MarkTable table, Iterable<(String, int)> rows) {
    return _run(rows, (Batch batch, (String, int) row) {
      batch.rawInsert(
        'INSERT OR IGNORE INTO ${table.name} (${table.idColumn}, ${table.timeColumn}) VALUES (?, ?)',
        <Object?>[row.$1, row.$2],
      );
    });
  }

  Future<void> searches(Iterable<SearchRow> rows) {
    return _run(rows, (Batch batch, SearchRow s) {
      batch.rawInsert(
        'INSERT OR IGNORE INTO search_history (query, use_count, last_used_at) VALUES (?, ?, ?)',
        <Object?>[s.query, s.count, s.lastUsedAt],
      );
      batch.rawUpdate(
        'UPDATE search_history SET use_count = MAX(use_count, ?), last_used_at = MAX(last_used_at, ?) '
        'WHERE query = ?',
        <Object?>[s.count, s.lastUsedAt, s.query],
      );
    });
  }

  /// Adds missing videos at the end and keeps the order of existing ones. A
  /// playlist that already exists keeps the name the user gave it.
  Future<void> playlist({
    required String id,
    required String name,
    required List<(String, int)> items,
    String description = '',
    int? createdAt,
  }) async {
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _db.rawInsert(
      'INSERT OR IGNORE INTO playlists (id, name, description, is_system, created_at, updated_at) '
      'VALUES (?, ?, ?, 0, ?, ?)',
      <Object?>[id, name, description, createdAt ?? now, now],
    );
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT COALESCE(MAX(position), -1) AS top FROM playlist_items WHERE playlist_id = ?',
      <Object?>[id],
    );
    int position = (rows.first['top'] as int?) ?? -1;
    await _run(items, (Batch batch, (String, int) item) {
      batch.rawInsert(
        'INSERT OR IGNORE INTO playlist_items (playlist_id, video_id, position, added_at) VALUES (?, ?, ?, ?)',
        <Object?>[id, item.$1, ++position, item.$2],
      );
    });
  }
}

enum MarkTable {
  likes('video_id', 'liked_at'),
  favorites('video_id', 'added_at'),
  subscriptions('channel_id', 'subscribed_at');

  const MarkTable(this.idColumn, this.timeColumn);

  final String idColumn;
  final String timeColumn;
}

class VideoRow {
  const VideoRow({
    required this.id,
    this.title = '',
    this.channelId = '',
    this.channelTitle = '',
    this.publishedAt,
    this._thumbnail = '',
    this.durationSeconds = 0,
    this.viewCount,
    this.categoryId,
    this.isShort = false,
  });

  final String id;
  final String title;
  final String channelId;
  final String channelTitle;
  final String? publishedAt;
  final String _thumbnail;
  final int durationSeconds;
  final int? viewCount;
  final String? categoryId;
  final bool isShort;

  /// Thumbnails have a fixed address, so imported videos get a picture
  /// without a request for each of them.
  String get thumbnail => _thumbnail.isNotEmpty ? _thumbnail : 'https://i.ytimg.com/vi/$id/hqdefault.jpg';
}

class ChannelRow {
  const ChannelRow({required this.id, this.title = '', this.avatar = '', this.subscriberCount});

  final String id;
  final String title;
  final String avatar;
  final int? subscriberCount;
}

class HistoryRow {
  const HistoryRow({
    required this.videoId,
    required this.watchedAt,
    this.playCount = 1,
    this.positionMs = 0,
    this.durationMs = 0,
  });

  final String videoId;
  final int watchedAt;
  final int playCount;
  final int positionMs;
  final int durationMs;
}

class SearchRow {
  const SearchRow({required this.query, required this.lastUsedAt, this.count = 1});

  final String query;
  final int lastUsedAt;
  final int count;
}
