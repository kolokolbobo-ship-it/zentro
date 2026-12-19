import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../../core/constants.dart';
import '../import_control.dart';
import '../local/app_database.dart';
import '../local/daos/interest_dao.dart';
import '../local/library_writer.dart';
import '../recommendations/interest_profile.dart';
import '../repositories/settings_repository.dart';
import '../takeout/takeout_importer.dart';
import '../youtube/models.dart';
import 'zentro_code_container.dart';
import 'zentro_code_payload.dart';

/// What the person making the file lets out of this device.
class ZentroCodeOptions {
  const ZentroCodeOptions({this.history = false, this.searches = true, this.settings = true});

  final bool history;
  final bool searches;
  final bool settings;

  ZentroCodeOptions copyWith({bool? history, bool? searches, bool? settings}) => ZentroCodeOptions(
    history: history ?? this.history,
    searches: searches ?? this.searches,
    settings: settings ?? this.settings,
  );
}

enum ZentroCodeMode {
  /// Adds to this device; nothing here is removed.
  merge,

  /// Sections present in the file take the place of what is here.
  replace,
}

class ZentroCodeService {
  ZentroCodeService(this._database);

  final AppDatabase _database;

  static const int _maxSeedChannels = 80;
  static const int _maxSeedTopics = 12;

  static String suggestedFileName(DateTime now) =>
      'zentro-${now.toIso8601String().substring(0, 10)}.${ZentroCodeContainer.extension}';

  // ---------------------------------------------------------------------------
  // Export
  // ---------------------------------------------------------------------------

  Future<ZentroProfile> collect(ZentroCodeOptions options, {DateTime? now}) async {
    final DateTime time = now ?? DateTime.now();
    final int nowMs = time.millisecondsSinceEpoch;

    // One transaction, so playback writing in the background cannot produce a
    // file that mixes two states.
    return _database.db.transaction((Transaction db) async {
      // A clock that once ran ahead must not make the file unreadable.
      int at(Object? v) => ((v as int?) ?? 0).clamp(0, nowMs);
      int positive(Object? v) => math.max((v as int?) ?? 0, 0);
      Future<List<Dated>> marks(MarkTable t) async => <Dated>[
        for (final Map<String, Object?> r in await db.query(t.name, orderBy: '${t.timeColumn} DESC'))
          (r[t.idColumn]! as String, at(r[t.timeColumn])),
      ];
      final List<Dated> likes = await marks(MarkTable.likes);
      final List<Dated> favorites = await marks(MarkTable.favorites);
      final List<Dated> subscriptions = await marks(MarkTable.subscriptions);
      final Map<String, String> settings = <String, String>{
        for (final Map<String, Object?> r in await db.query('settings'))
          r['key']! as String: (r['value'] as String?) ?? '',
      };

      final List<PortablePlaylist> playlists = <PortablePlaylist>[];
      for (final Map<String, Object?> p in await db.query('playlists', orderBy: 'created_at')) {
        final List<Map<String, Object?>> items = await db.query(
          'playlist_items',
          where: 'playlist_id = ?',
          whereArgs: <Object?>[p['id']],
          orderBy: 'position',
        );
        if (items.isEmpty && p['is_system'] == 1) continue;
        playlists.add(
          PortablePlaylist(
            id: p['id']! as String,
            name: p['name']! as String,
            description: (p['description'] as String?) ?? '',
            createdAt: at(p['created_at']),
            items: <Dated>[
              for (final Map<String, Object?> i in items) (i['video_id']! as String, at(i['added_at'])),
            ],
          ),
        );
      }

      final List<HistoryRow>? history = !options.history
          ? null
          : <HistoryRow>[
              for (final Map<String, Object?> h in await db.query('history', orderBy: 'watched_at DESC'))
                HistoryRow(
                  videoId: h['video_id']! as String,
                  watchedAt: at(h['watched_at']),
                  playCount: positive(h['play_count']),
                  positionMs: positive(h['position_ms']),
                  durationMs: positive(h['duration_ms']),
                ),
            ];
      final List<SearchRow>? searches = !options.searches
          ? null
          : <SearchRow>[
              for (final Map<String, Object?> s in await db.query('search_history'))
                SearchRow(
                  query: s['query']! as String,
                  count: positive(s['use_count']),
                  lastUsedAt: at(s['last_used_at']),
                ),
            ];

      return ZentroProfile(
        createdAt: time,
        appVersion: appVersion,
        seeds: await _seeds(
          db,
          includeHistory: options.history,
          resetAt: int.tryParse(settings[SettingsRepository.recommendationResetKey] ?? '') ?? 0,
          now: time,
        ),
        blocked: <BlockedTopic>[
          for (final Map<String, Object?> b in await db.query('blocked_categories'))
            (id: b['category_id']! as String, title: (b['title'] as String?) ?? '', at: at(b['blocked_at'])),
        ],
        dismissed: <Dated>[
          for (final Map<String, Object?> d in await db.query('dismissed_videos'))
            (d['video_id']! as String, at(d['dismissed_at'])),
        ],
        subscriptions: subscriptions,
        likes: likes,
        favorites: favorites,
        playlists: playlists,
        history: history,
        searches: searches,
        settings: options.settings ? ZentroProfile.portableSettings(settings) : null,
        videos: <String, VideoRow>{
          for (final Map<String, Object?> row in await _rows(
            db,
            'videos',
            _videoIds(likes, favorites, playlists, history),
          ))
            row['id']! as String: _videoRow(Video.fromDb(row), row['is_short'] == 1),
        },
        channels: <String, ChannelRow>{
          for (final Map<String, Object?> row in await _rows(
            db,
            'channels',
            subscriptions.map((Dated d) => d.$1).toSet(),
          ))
            row['id']! as String: ChannelRow(
              id: row['id']! as String,
              title: (row['title'] as String?) ?? '',
              avatar: (row['avatar_url'] as String?) ?? '',
              subscriberCount: cleanCount(row['subscriber_count'] as int?),
            ),
        },
      );
    });
  }

  static Set<String> _videoIds(
    List<Dated> likes,
    List<Dated> favorites,
    List<PortablePlaylist> playlists,
    List<HistoryRow>? history,
  ) => <String>{
    for (final Dated d in likes) d.$1,
    for (final Dated d in favorites) d.$1,
    for (final PortablePlaylist p in playlists) ...p.items.map((Dated d) => d.$1),
    ...?history?.map((HistoryRow h) => h.videoId),
  };

  static VideoRow _videoRow(Video v, bool isShort) => VideoRow(
    id: v.id,
    title: v.title,
    channelId: v.channelId,
    channelTitle: v.channelTitle,
    publishedAt: v.publishedAt?.toUtc().toIso8601String(),
    thumbnail: v.thumbnailUrl,
    durationSeconds: v.duration.inSeconds,
    viewCount: v.viewCount,
    categoryId: v.categoryId,
    isShort: isShort,
  );

  static Future<List<Map<String, Object?>>> _rows(DatabaseExecutor db, String table, Set<String> ids) async {
    final List<String> all = ids.toList(growable: false);
    final List<Map<String, Object?>> out = <Map<String, Object?>>[];
    for (int i = 0; i < all.length; i += 500) {
      final List<String> part = all.sublist(i, math.min(i + 500, all.length));
      out.addAll(
        await db.query(
          table,
          where: 'id IN (${List<String>.filled(part.length, '?').join(',')})',
          whereArgs: part,
        ),
      );
    }
    return out;
  }

  /// Interests imported here earlier always travel. When the history stays at
  /// home, what was learned from it travels instead as plain channel and topic
  /// weights, so recommendations survive without saying what was watched.
  /// Likes are in the file themselves and are not counted twice.
  static Future<List<InterestSeed>> _seeds(
    DatabaseExecutor db, {
    required bool includeHistory,
    required int resetAt,
    required DateTime now,
  }) async {
    final InterestProfile profile = computeInterestProfile(
      history: includeHistory
          ? const <HistoryEntry>[]
          : <HistoryEntry>[
              for (final Map<String, Object?> row in await db.rawQuery(
                'SELECT v.*, h.position_ms, h.duration_ms, h.play_count, h.watched_at FROM history h '
                'JOIN videos v ON v.id = h.video_id ORDER BY h.watched_at DESC LIMIT 500',
              ))
                HistoryEntry(
                  video: Video.fromDb(row),
                  position: Duration(milliseconds: (row['position_ms'] as int?) ?? 0),
                  duration: Duration(milliseconds: (row['duration_ms'] as int?) ?? 0),
                  playCount: (row['play_count'] as int?) ?? 1,
                  watchedAt: DateTime.fromMillisecondsSinceEpoch((row['watched_at'] as int?) ?? 0),
                ),
            ],
      likes: const <(Video, DateTime)>[],
      seeds: (await db.query(InterestDao.table)).map(InterestSeed.fromDb).toList(growable: false),
      now: now,
      resetAtMs: resetAt,
    );
    InterestSeed seed(InterestKind kind, String key, double weight) => InterestSeed(
      source: InterestSeed.sourceZentro,
      kind: kind,
      key: key,
      title: kind == InterestKind.channel ? (profile.channelTitles[key] ?? '') : '',
      weight: math.min(weight, 1000),
      signals: 1,
      createdAt: now,
    );
    return <InterestSeed>[
      for (final String id in profile.topChannels(count: _maxSeedChannels))
        seed(InterestKind.channel, id, profile.channelScores[id]!),
      for (final String id in profile.topCategories(count: _maxSeedTopics))
        seed(InterestKind.topic, id, profile.categoryScores[id]!),
    ];
  }

  static Future<Uint8List> seal(ZentroProfile profile, String password) async =>
      ZentroCodeContainer.seal(await Isolate.run(profile.encode), password);

  // ---------------------------------------------------------------------------
  // Import
  // ---------------------------------------------------------------------------

  static Future<ZentroProfile> open(Uint8List file, String password) async {
    final String json = await ZentroCodeContainer.open(file, password);
    return Isolate.run(() => ZentroProfile.decode(json));
  }

  /// Writes the profile in one transaction: it arrives whole or not at all.
  Future<void> apply(
    ZentroProfile profile, {
    required ZentroCodeMode mode,
    required ImportCancelToken cancel,
    bool applySettings = true,
    void Function(double fraction)? onProgress,
    DateTime? now,
  }) async {
    final DateTime time = now ?? DateTime.now();
    final List<HistoryRow> history = profile.history ?? const <HistoryRow>[];
    final List<SearchRow> searches = profile.searches ?? const <SearchRow>[];
    final Set<String> videoIds = _videoIds(profile.likes, profile.favorites, profile.playlists, history);
    final int total =
        videoIds.length +
        history.length +
        searches.length +
        profile.subscriptions.length * 2 +
        profile.likes.length +
        profile.favorites.length +
        profile.playlistItems;
    int done = 0;

    await _database.db.transaction((Transaction txn) async {
      if (mode == ZentroCodeMode.replace) {
        for (final String table in <String>[
          'subscriptions',
          'likes',
          'favorites',
          'playlist_items',
          'blocked_categories',
          'dismissed_videos',
          InterestDao.table,
          if (profile.history != null) 'history',
          if (profile.searches != null) 'search_history',
        ]) {
          await txn.delete(table);
        }
        await txn.delete('playlists', where: 'is_system = 0');
        // It describes interests that were just replaced.
        await txn.delete('settings', where: 'key = ?', whereArgs: <Object?>[TakeoutImporter.summaryKey]);
      }

      final LibraryWriter writer = LibraryWriter(
        txn,
        cancel: cancel,
        onRows: (int rows) {
          done += rows;
          if (total > 0) onProgress?.call((done / total).clamp(0, 1));
        },
      );
      await writer.videos(videoIds.map((String id) => profile.videos[id] ?? VideoRow(id: id)));
      await writer.channels(
        profile.subscriptions.map((Dated d) => profile.channels[d.$1] ?? ChannelRow(id: d.$1)),
      );
      await writer.marks(MarkTable.subscriptions, profile.subscriptions);
      await writer.marks(MarkTable.likes, profile.likes);
      await writer.marks(MarkTable.favorites, profile.favorites);
      await writer.history(history);
      await writer.searches(searches);
      for (final PortablePlaylist p in profile.playlists) {
        await writer.playlist(
          id: p.id,
          name: p.name.isEmpty ? p.id : p.name,
          description: p.description,
          createdAt: p.createdAt,
          items: p.items,
        );
      }

      final Batch controls = txn.batch();
      for (final BlockedTopic b in profile.blocked) {
        controls.insert('blocked_categories', <String, Object?>{
          'category_id': b.id,
          'title': b.title,
          'blocked_at': b.at,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      for (final Dated d in profile.dismissed) {
        controls.insert('dismissed_videos', <String, Object?>{
          'video_id': d.$1,
          'dismissed_at': d.$2,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      if (applySettings) {
        for (final MapEntry<String, String> e in (profile.settings ?? const <String, String>{}).entries) {
          controls.insert('settings', <String, Object?>{
            'key': e.key,
            'value': e.value,
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      await controls.commit(noResult: true);

      if (profile.seeds.isNotEmpty) {
        await InterestDao.replaceSource(txn, InterestSeed.sourceZentro, <InterestSeed>[
          for (final InterestSeed s in profile.seeds)
            InterestSeed(
              source: InterestSeed.sourceZentro,
              kind: s.kind,
              key: s.key,
              title: s.title,
              weight: s.weight,
              signals: s.signals,
              // Weights were brought up to date when the file was made, and a
              // reset done on this device earlier must not swallow them.
              createdAt: time,
            ),
        ]);
      }
      cancel.throwIfCancelled();
    });
  }
}
