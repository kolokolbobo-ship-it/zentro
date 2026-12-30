import 'dart:math';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../../youtube/models.dart';
import 'channel_dao.dart';
import 'video_dao.dart';

class LibraryDao {
  LibraryDao(this._db, this._channels, this._videos);

  final Database _db;
  final ChannelDao _channels;
  final VideoDao _videos;

  static const String watchLaterId = 'system_watch_later';

  // ---------------------------------------------------------------------------
  // Favorites
  // ---------------------------------------------------------------------------

  Future<bool> isFavorite(String videoId) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'favorites',
      columns: <String>['video_id'],
      where: 'video_id = ?',
      whereArgs: <Object?>[videoId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<bool> toggleFavorite(Video video) async {
    await _videos.upsert(video);
    final bool already = await isFavorite(video.id);
    if (already) {
      await _db.delete('favorites', where: 'video_id = ?', whereArgs: <Object?>[video.id]);
      return false;
    }
    await _db.insert(
      'favorites',
      <String, Object?>{
        'video_id': video.id,
        'added_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return true;
  }

  Future<List<Video>> favorites({int limit = 200, int offset = 0}) async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      '''
      SELECT v.* FROM favorites f
      JOIN videos v ON v.id = f.video_id
      ORDER BY f.added_at DESC
      LIMIT ? OFFSET ?
      ''',
      <Object?>[limit, offset],
    );
    return rows.map(Video.fromDb).toList(growable: false);
  }

  Future<int> favoriteCount() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery('SELECT COUNT(*) AS c FROM favorites');
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<void> clearFavorites() async => _db.delete('favorites');

  // ---------------------------------------------------------------------------
  // Likes (local-only thumbs up; replaces the removed Favorite action)
  // ---------------------------------------------------------------------------

  Future<bool> isLiked(String videoId) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'likes',
      columns: <String>['video_id'],
      where: 'video_id = ?',
      whereArgs: <Object?>[videoId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<bool> toggleLike(Video video) async {
    await _videos.upsert(video);
    final bool already = await isLiked(video.id);
    if (already) {
      await _db.delete('likes', where: 'video_id = ?', whereArgs: <Object?>[video.id]);
      return false;
    }
    await _db.insert(
      'likes',
      <String, Object?>{
        'video_id': video.id,
        'liked_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return true;
  }

  Future<List<Video>> likedVideos({int limit = 200, int offset = 0}) async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      '''
      SELECT v.* FROM likes l
      JOIN videos v ON v.id = l.video_id
      ORDER BY l.liked_at DESC
      LIMIT ? OFFSET ?
      ''',
      <Object?>[limit, offset],
    );
    return rows.map(Video.fromDb).toList(growable: false);
  }

  Future<Set<String>> likedVideoIds() async {
    final List<Map<String, Object?>> rows = await _db.query(
      'likes',
      columns: <String>['video_id'],
    );
    return rows.map((Map<String, Object?> row) => row['video_id'] as String).toSet();
  }

  /// Liked videos together with when they were liked (for recency decay and
  /// for honoring recommendation-profile reset timestamps).
  Future<List<(Video, DateTime)>> likedWithTimes({int limit = 500}) async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      '''
      SELECT v.*, l.liked_at FROM likes l
      JOIN videos v ON v.id = l.video_id
      ORDER BY l.liked_at DESC
      LIMIT ?
      ''',
      <Object?>[limit],
    );
    return rows
        .map(
          (Map<String, Object?> row) => (
            Video.fromDb(row),
            DateTime.fromMillisecondsSinceEpoch((row['liked_at'] as int?) ?? 0),
          ),
        )
        .toList(growable: false);
  }

  Future<int> likeCount() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery('SELECT COUNT(*) AS c FROM likes');
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<void> clearLikes() async => _db.delete('likes');

  // ---------------------------------------------------------------------------
  // Recommendation controls: blocked categories and dismissed videos
  // ---------------------------------------------------------------------------

  Future<void> blockCategory(String categoryId, String title) async {
    await _db.insert(
      'blocked_categories',
      <String, Object?>{
        'category_id': categoryId,
        'title': title,
        'blocked_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> unblockCategory(String categoryId) async {
    await _db.delete('blocked_categories', where: 'category_id = ?', whereArgs: <Object?>[categoryId]);
  }

  Future<Set<String>> blockedCategoryIds() async {
    final List<Map<String, Object?>> rows = await _db.query(
      'blocked_categories',
      columns: <String>['category_id'],
    );
    return rows.map((Map<String, Object?> row) => row['category_id'] as String).toSet();
  }

  Future<List<({String id, String title})>> blockedCategories() async {
    final List<Map<String, Object?>> rows = await _db.query(
      'blocked_categories',
      orderBy: 'blocked_at DESC',
    );
    return rows
        .map(
          (Map<String, Object?> row) => (
            id: (row['category_id'] as String?) ?? '',
            title: (row['title'] as String?) ?? '',
          ),
        )
        .toList(growable: false);
  }

  Future<void> dismissVideo(String videoId) async {
    await _db.insert(
      'dismissed_videos',
      <String, Object?>{
        'video_id': videoId,
        'dismissed_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> undismissVideo(String videoId) async {
    await _db.delete('dismissed_videos', where: 'video_id = ?', whereArgs: <Object?>[videoId]);
  }

  Future<Set<String>> dismissedVideoIds() async {
    final List<Map<String, Object?>> rows = await _db.query(
      'dismissed_videos',
      columns: <String>['video_id'],
    );
    return rows.map((Map<String, Object?> row) => row['video_id'] as String).toSet();
  }

  Future<void> clearDismissed() async => _db.delete('dismissed_videos');

  Future<int> dismissedCount() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT COUNT(*) AS c FROM dismissed_videos',
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<void> clearRecommendationControls() async {
    await _db.delete('blocked_categories');
    await _db.delete('dismissed_videos');
  }

  // ---------------------------------------------------------------------------
  // Subscriptions
  // ---------------------------------------------------------------------------

  Future<bool> isSubscribed(String channelId) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'subscriptions',
      columns: <String>['channel_id'],
      where: 'channel_id = ?',
      whereArgs: <Object?>[channelId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> subscribe(Channel channel) async {
    await _channels.upsert(channel);
    await _db.insert(
      'subscriptions',
      <String, Object?>{
        'channel_id': channel.id,
        'subscribed_at': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> unsubscribe(String channelId) async {
    await _db.delete('subscriptions', where: 'channel_id = ?', whereArgs: <Object?>[channelId]);
  }

  Future<List<Channel>> subscriptions() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      '''
      SELECT c.* FROM subscriptions s
      JOIN channels c ON c.id = s.channel_id
      ORDER BY s.subscribed_at DESC
      ''',
    );
    return rows.map(Channel.fromDb).toList(growable: false);
  }

  Future<int> subscriptionCount() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery('SELECT COUNT(*) AS c FROM subscriptions');
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  // ---------------------------------------------------------------------------
  // Playlists
  // ---------------------------------------------------------------------------

  Future<LocalPlaylist?> playlist(String id) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'playlists',
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final Map<String, Object?> row = rows.first;
    return LocalPlaylist(
      id: row['id'] as String,
      name: row['name'] as String,
      description: (row['description'] as String?) ?? '',
      isSystem: (row['is_system'] as int?) == 1,
      createdAt: DateTime.fromMillisecondsSinceEpoch((row['created_at'] as int?) ?? 0),
      updatedAt: DateTime.fromMillisecondsSinceEpoch((row['updated_at'] as int?) ?? 0),
    );
  }

  Future<List<LocalPlaylist>> playlists() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery('''
      SELECT p.*,
        (SELECT COUNT(*) FROM playlist_items i WHERE i.playlist_id = p.id) AS item_count
      FROM playlists p
      ORDER BY p.is_system DESC, p.updated_at DESC
    ''');
    // One question for each: Android 10 has no window functions.
    final Batch batch = _db.batch();
    for (final Map<String, Object?> row in rows) {
      batch.rawQuery(
        '''
        SELECT v.thumbnail_url FROM playlist_items i JOIN videos v ON v.id = i.video_id
        WHERE i.playlist_id = ? AND v.thumbnail_url <> '' ORDER BY i.position LIMIT 4
        ''',
        <Object?>[row['id']],
      );
    }
    final List<Object?> covers = await batch.commit();
    return <LocalPlaylist>[
      for (final (int i, Map<String, Object?> row) in rows.indexed)
        LocalPlaylist(
          id: row['id'] as String,
          name: row['name'] as String,
          description: (row['description'] as String?) ?? '',
          isSystem: (row['is_system'] as int?) == 1,
          createdAt: DateTime.fromMillisecondsSinceEpoch((row['created_at'] as int?) ?? 0),
          updatedAt: DateTime.fromMillisecondsSinceEpoch((row['updated_at'] as int?) ?? 0),
          itemCount: (row['item_count'] as int?) ?? 0,
          covers: <String>[
            for (final Object? cover in covers[i]! as List<Object?>)
              (cover! as Map<Object?, Object?>)['thumbnail_url']! as String,
          ],
        ),
    ];
  }

  Future<LocalPlaylist> createPlaylist({
    required String name,
    String description = '',
  }) async {
    final String cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('Playlist name cannot be empty');
    }
    final String id = const Uuid().v4();
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _db.insert('playlists', <String, Object?>{
      'id': id,
      'name': cleanName,
      'description': description.trim(),
      'is_system': 0,
      'created_at': now,
      'updated_at': now,
    });
    return LocalPlaylist(
      id: id,
      name: cleanName,
      description: description.trim(),
      createdAt: DateTime.fromMillisecondsSinceEpoch(now),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(now),
    );
  }

  Future<void> updatePlaylist(String id, {String? name, String? description}) async {
    final Map<String, Object?> values = <String, Object?>{};
    if (name != null && name.trim().isNotEmpty) values['name'] = name.trim();
    if (description != null) values['description'] = description.trim();
    if (values.isEmpty) return;
    values['updated_at'] = DateTime.now().millisecondsSinceEpoch;
    await _db.update('playlists', values, where: 'id = ?', whereArgs: <Object?>[id]);
  }

  Future<void> deletePlaylist(String id) async {
    final LocalPlaylist? existing = await playlist(id);
    if (existing == null) return;
    if (existing.isSystem || id == watchLaterId) {
      throw StateError('System playlists cannot be deleted');
    }
    await _db.delete('playlists', where: 'id = ?', whereArgs: <Object?>[id]);
  }

  Future<bool> addToPlaylist(String playlistId, Video video) async {
    await _videos.upsert(video);
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      'SELECT COALESCE(MAX(position), -1) AS max_position FROM playlist_items WHERE playlist_id = ?',
      <Object?>[playlistId],
    );
    final int nextPosition = ((rows.first['max_position'] as int?) ?? -1) + 1;
    final int inserted = await _db.rawInsert(
      '''
      INSERT OR IGNORE INTO playlist_items (playlist_id, video_id, position, added_at)
      VALUES (?, ?, ?, ?)
      ''',
      <Object?>[playlistId, video.id, nextPosition, DateTime.now().millisecondsSinceEpoch],
    );
    if (inserted > 0) {
      await _db.update(
        'playlists',
        <String, Object?>{'updated_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: <Object?>[playlistId],
      );
    }
    return inserted > 0;
  }

  /// Adds many at once, in their order. Returns those that were not there.
  Future<List<String>> addAllToPlaylist(String playlistId, List<Video> videos) async {
    await _videos.upsertAll(videos);
    return _db.transaction((Transaction txn) async {
      final int now = DateTime.now().millisecondsSinceEpoch;
      int position =
          Sqflite.firstIntValue(
            await txn.rawQuery(
              'SELECT COALESCE(MAX(position), -1) + 1 FROM playlist_items WHERE playlist_id = ?',
              <Object?>[playlistId],
            ),
          ) ??
          0;
      final Set<String> there = <String>{
        for (final Map<String, Object?> row in await txn.query(
          'playlist_items',
          columns: <String>['video_id'],
          where: 'playlist_id = ?',
          whereArgs: <Object?>[playlistId],
        ))
          row['video_id']! as String,
      };
      final List<String> added = <String>[];
      final Batch batch = txn.batch();
      for (final Video video in videos) {
        if (!there.add(video.id)) continue;
        added.add(video.id);
        batch.insert('playlist_items', <String, Object?>{
          'playlist_id': playlistId,
          'video_id': video.id,
          'position': position++,
          'added_at': now,
        });
      }
      batch.update('playlists', <String, Object?>{'updated_at': now}, where: 'id = ?', whereArgs: <Object?>[playlistId]);
      await batch.commit(noResult: true);
      return added;
    });
  }

  Future<void> removeFromPlaylist(String playlistId, String videoId) async {
    await _db.delete(
      'playlist_items',
      where: 'playlist_id = ? AND video_id = ?',
      whereArgs: <Object?>[playlistId, videoId],
    );
    await _db.update(
      'playlists',
      <String, Object?>{'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: <Object?>[playlistId],
    );
  }

  Future<void> clearPlaylist(String playlistId) async {
    await _db.delete('playlist_items', where: 'playlist_id = ?', whereArgs: <Object?>[playlistId]);
  }

  Future<List<Video>> playlistItems(String playlistId) async {
    final List<Map<String, Object?>> rows = await _db.rawQuery(
      '''
      SELECT v.* FROM playlist_items i
      JOIN videos v ON v.id = i.video_id
      WHERE i.playlist_id = ?
      ORDER BY i.position ASC
      ''',
      <Object?>[playlistId],
    );
    return rows.map(Video.fromDb).toList(growable: false);
  }

  Future<void> reorderPlaylist(String playlistId, List<String> orderedVideoIds) async {
    await _db.transaction((Transaction txn) async {
      final Batch batch = txn.batch();
      for (int i = 0; i < orderedVideoIds.length; i++) {
        batch.update(
          'playlist_items',
          <String, Object?>{'position': i},
          where: 'playlist_id = ? AND video_id = ?',
          whereArgs: <Object?>[playlistId, orderedVideoIds[i]],
        );
      }
      batch.update(
        'playlists',
        <String, Object?>{'updated_at': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: <Object?>[playlistId],
      );
      await batch.commit(noResult: true);
    });
  }

  Future<bool> isInPlaylist(String playlistId, String videoId) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'playlist_items',
      columns: <String>['video_id'],
      where: 'playlist_id = ? AND video_id = ?',
      whereArgs: <Object?>[playlistId, videoId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> addToWatchLater(Video video) => addToPlaylist(watchLaterId, video);

  // ---------------------------------------------------------------------------
  // Search history
  // ---------------------------------------------------------------------------

  Future<void> recordSearch(String query) async {
    final String clean = query.trim();
    if (clean.isEmpty) return;
    final int now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction((Transaction txn) async {
      final int updated = await txn.rawUpdate(
        'UPDATE search_history SET use_count = use_count + 1, last_used_at = ? WHERE query = ?',
        <Object?>[now, clean],
      );
      if (updated == 0) {
        await txn.insert('search_history', <String, Object?>{'query': clean, 'last_used_at': now});
      }
    });
  }

  Future<List<String>> searchHistory({int limit = 20}) async {
    final List<Map<String, Object?>> rows = await _db.query(
      'search_history',
      columns: <String>['query'],
      orderBy: 'last_used_at DESC',
      limit: limit,
    );
    return rows.map((Map<String, Object?> row) => row['query'] as String).toList(growable: false);
  }

  Future<List<String>> searchSuggestions(String prefix, {int limit = 8}) async {
    final String clean = prefix.trim();
    if (clean.isEmpty) return searchHistory(limit: limit);
    final List<Map<String, Object?>> rows = await _db.query(
      'search_history',
      columns: <String>['query'],
      where: 'query LIKE ?',
      whereArgs: <Object?>['$clean%'],
      orderBy: 'use_count DESC, last_used_at DESC',
      limit: limit,
    );
    return rows.map((Map<String, Object?> row) => row['query'] as String).toList(growable: false);
  }

  Future<void> removeSearch(String query) async {
    await _db.delete('search_history', where: 'query = ?', whereArgs: <Object?>[query]);
  }

  Future<void> clearSearchHistory() async {
    await _db.delete('search_history');
  }

  // ---------------------------------------------------------------------------
  // Aggregate
  // ---------------------------------------------------------------------------

  Future<LibraryStats> stats() async {
    final List<Map<String, Object?>> rows = await _db.rawQuery('''
      SELECT
        (SELECT COUNT(*) FROM history) AS history,
        (SELECT COUNT(*) FROM favorites) AS favorites,
        (SELECT COUNT(*) FROM likes) AS likes,
        (SELECT COUNT(*) FROM subscriptions) AS subscriptions,
        (SELECT COUNT(*) FROM playlists WHERE is_system = 0) AS playlists,
        (SELECT COUNT(*) FROM playlist_items) AS saved
    ''');
    final Map<String, Object?> row = rows.first;
    return LibraryStats(
      history: (row['history'] as int?) ?? 0,
      favorites: (row['favorites'] as int?) ?? 0,
      likes: (row['likes'] as int?) ?? 0,
      subscriptions: (row['subscriptions'] as int?) ?? 0,
      playlists: (row['playlists'] as int?) ?? 0,
      savedVideos: (row['saved'] as int?) ?? 0,
      randomSeed: Random().nextInt(1 << 31),
    );
  }
}

class LibraryStats {
  const LibraryStats({
    required this.history,
    required this.favorites,
    required this.likes,
    required this.subscriptions,
    required this.playlists,
    required this.savedVideos,
    required this.randomSeed,
  });

  final int history;
  final int favorites;
  final int likes;
  final int subscriptions;
  final int playlists;
  final int savedVideos;
  final int randomSeed;
}
