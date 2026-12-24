import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../local/app_database.dart';
import '../local/daos/interest_dao.dart';
import '../local/daos/library_dao.dart';
import '../local/library_writer.dart';
import '../recommendations/interest_profile.dart';
import 'import_control.dart';
import 'imported_library.dart';

/// What actually changed. Counts are new rows, so a repeated import says 0.
class ImportResult {
  const ImportResult({
    required this.history,
    required this.subscriptions,
    required this.likes,
    required this.playlists,
    required this.playlistItems,
    required this.interests,
  });

  final int history;
  final int subscriptions;
  final int likes;
  final int playlists;
  final int playlistItems;
  final int interests;
}

/// Where the current imported interests came from, for the Interests screen.
class ImportSummary {
  const ImportSummary({
    required this.at,
    required this.videos,
    required this.subscriptions,
    required this.confidence,
  });

  final DateTime at;
  final int videos;
  final int subscriptions;
  final ImportConfidence confidence;

  String encode() => jsonEncode(<String, Object?>{
    'at': at.millisecondsSinceEpoch,
    'videos': videos,
    'subscriptions': subscriptions,
    'confidence': confidence.name,
  });

  static ImportSummary? decode(String? value) {
    if (value == null || value.isEmpty) return null;
    try {
      final Map<String, dynamic> json = jsonDecode(value) as Map<String, dynamic>;
      return ImportSummary(
        at: DateTime.fromMillisecondsSinceEpoch(json['at'] as int),
        videos: json['videos'] as int,
        subscriptions: json['subscriptions'] as int,
        confidence: ImportConfidence.values.byName(json['confidence'] as String),
      );
    } catch (_) {
      return null;
    }
  }
}

class LibraryImporter {
  LibraryImporter(this._database);

  final AppDatabase _database;

  static const String summaryKey = 'import.youtube';

  /// Writes the library in one transaction: either everything arrives or
  /// nothing changes. Without [history] what was watched only shapes the
  /// interests.
  Future<ImportResult> apply(
    ImportedLibrary data, {
    required ImportCancelToken cancel,
    bool history = true,
    DateTime? now,
  }) async {
    final DateTime time = now ?? DateTime.now();
    final int nowMs = time.millisecondsSinceEpoch;

    final List<ImportedVideo> watched = !history
        ? const <ImportedVideo>[]
        // Without a date an entry has no place in a dated history.
        : data.videos.values.where((ImportedVideo v) => v.lastWatched != null).toList(growable: false);
    final List<ImportedPlaylist> playlists = data.playlists
        .where((ImportedPlaylist p) => p.role != ImportedPlaylistRole.liked && p.items.isNotEmpty)
        .toList(growable: false);
    final Map<String, int> liked = <String, int>{
      for (final ImportedPlaylistItem item in data.liked) item.videoId: _ms(item.addedAt, nowMs),
    };
    final Set<String> videoIds = <String>{
      ...watched.map((ImportedVideo v) => v.id),
      ...liked.keys,
      for (final ImportedPlaylist p in playlists) ...p.items.map((ImportedPlaylistItem i) => i.videoId),
    };
    final Map<String, String> subscriptions = data.subscriptions;

    return _database.db.transaction((Transaction txn) async {
      final Map<String, int> before = await _counts(txn);
      final LibraryWriter writer = LibraryWriter(txn, cancel: cancel);
      await writer.videos(
        videoIds.map((String id) {
          final ImportedVideo? v = data.videos[id];
          return VideoRow(
            id: id,
            title: v?.title ?? '',
            channelId: v?.channelId ?? '',
            channelTitle: v?.channelTitle ?? '',
          );
        }),
      );
      await writer.history(
        watched.map(
          (ImportedVideo v) => HistoryRow(
            videoId: v.id,
            watchedAt: v.lastWatched!.millisecondsSinceEpoch,
            playCount: v.count,
          ),
        ),
      );
      await writer.channels(
        subscriptions.entries.map((MapEntry<String, String> e) => ChannelRow(id: e.key, title: e.value)),
      );
      // YouTube does not give subscription dates. One step apart keeps its order.
      int step = 0;
      await writer.marks(
        MarkTable.subscriptions,
        subscriptions.keys.map((String id) => (id, nowMs - step++)),
      );
      await writer.marks(MarkTable.likes, liked.entries.map((MapEntry<String, int> e) => (e.key, e.value)));
      for (final ImportedPlaylist p in playlists) {
        final bool later = p.role == ImportedPlaylistRole.watchLater;
        await writer.playlist(
          id: later ? LibraryDao.watchLaterId : 'yt_${p.youtubeId}',
          name: p.name,
          items: <(String, int)>[
            for (final ImportedPlaylistItem i in p.items) (i.videoId, _ms(i.addedAt, nowMs)),
          ],
        );
      }

      final List<InterestSeed> seeds = seedsFrom(data.analysis, time);
      await InterestDao.replaceSource(txn, InterestSeed.sourceYouTube, seeds);
      await txn.insert('settings', <String, Object?>{
        'key': summaryKey,
        'value': ImportSummary(
          at: time,
          videos: data.videos.length,
          subscriptions: data.subscriptions.length,
          confidence: data.analysis.confidence,
        ).encode(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      cancel.throwIfCancelled();

      final Map<String, int> after = await _counts(txn);
      int added(String table) => after[table]! - before[table]!;
      return ImportResult(
        history: added('history'),
        subscriptions: added('subscriptions'),
        likes: added('likes'),
        playlists: added('playlists'),
        playlistItems: added('playlist_items'),
        interests: seeds.length,
      );
    });
  }

  static List<InterestSeed> seedsFrom(ImportAnalysis analysis, DateTime at) => <InterestSeed>[
    for (final (InterestKind kind, List<ImportedInterest> interests) in <(InterestKind, List<ImportedInterest>)>[
      (InterestKind.channel, analysis.channels),
      (InterestKind.topic, analysis.topics),
    ])
      for (final ImportedInterest i in interests)
        InterestSeed(
          source: InterestSeed.sourceYouTube,
          kind: kind,
          key: i.key,
          title: kind == InterestKind.channel ? i.title : '',
          weight: i.weight,
          signals: i.signals,
          createdAt: at,
        ),
  ];

  static int _ms(DateTime? time, int fallback) => time?.millisecondsSinceEpoch ?? fallback;

  static Future<Map<String, int>> _counts(DatabaseExecutor db) async => <String, int>{
    for (final String table in const <String>[
      'history', 'subscriptions', 'likes', 'playlists', 'playlist_items', //
    ])
      table: Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $table')) ?? 0,
  };
}
